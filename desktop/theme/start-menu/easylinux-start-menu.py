#!/usr/bin/env python3
"""Minimal Windows-11-like Start menu for XFCE/easyset (portable, no app descriptions)."""
import configparser
from datetime import datetime, timezone
import json
import mimetypes
import os
from pathlib import Path
import re
import shlex
import signal
import subprocess
import time
from urllib.parse import unquote, urlparse
import xml.etree.ElementTree as ET

try:
    import gi
    gi.require_version('Gtk', '3.0')
    from gi.repository import Gtk, Gdk, Gio, GLib, Pango, GdkPixbuf
    HAS_GTK = True
except Exception:
    HAS_GTK = False
    Gtk = Gdk = Gio = GLib = Pango = GdkPixbuf = None

PID_FILE = Path(os.environ.get('XDG_RUNTIME_DIR') or '/tmp') / 'easylinux-start-menu.pid'

APP_DIRS = [
    Path(os.environ.get('XDG_DATA_HOME', Path.home() / '.local/share')) / 'applications',
    Path(os.environ.get('XDG_DATA_HOME', Path.home() / '.local/share')) / 'flatpak/exports/share/applications',
    Path('/usr/local/share/applications'),
    Path('/usr/share/applications'),
    Path('/var/lib/flatpak/exports/share/applications'),
    Path('/var/lib/snapd/desktop/applications'),
]
CONF = Path(os.environ.get('XDG_CONFIG_HOME', Path.home() / '.config')) / 'easylinux/start-menu.json'
DEFAULT_PINNED = [
    'xfce4-web-browser.desktop', 'xfce4-mail-reader.desktop', 'xfce4-file-manager.desktop',
    'xfce4-terminal-emulator.desktop', 'xfce-settings-manager.desktop',
]

RECENT_DEFAULT_LIMIT = 6
RECENT_EXPANDED_LIMIT = 24
RECENT_ADDED_DAYS = 7
RECENT_ADDED_MAX = 3
RECENT_ADDED_BULK_LIMIT = 15
RECENT_STORED_MAX = 60

IGNORED_WINDOW_CLASSES = frozenset({
    'xfce4-panel', 'xfdesktop', 'xfwm4', 'wrapper-2.0',
    'easylinux-start-menu', 'ulauncher', 'polkit-gnome-authentication-agent-1',
})
TEMP_PREFIXES = ('/tmp/', '/var/tmp/')


def _power_icon(name, size, fg):
    # distinct inline icons (avoid easyset theme mapping reboot==shutdown)
    svgs = {
        'lock': '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><g fill="none" stroke="%s" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><rect x="6" y="10" width="12" height="10" rx="2"/><path d="M8 10V7a4 4 0 0 1 8 0v3"/></g></svg>',
        'sleep': '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><g fill="none" stroke="%s" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M14.5 3.5a7.5 7.5 0 1 0 6 10.5A6 6 0 0 1 14.5 3.5z"/></g></svg>',
        'logout': '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><g fill="none" stroke="%s" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M10 4.5H6A1.5 1.5 0 0 0 4.5 6v12A1.5 1.5 0 0 0 6 19.5h4M14.5 8l4 4-4 4M18.5 12H9.5"/></g></svg>',
        'restart': '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><g fill="none" stroke="%s" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M20 12a8 8 0 1 1-2.34-5.66"/><path d="M20 4v5h-5"/></g></svg>',
        'shutdown': '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><g fill="none" stroke="%s" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3v9M7.5 6.2a7 7 0 1 0 9 0"/></g></svg>',
    }
    svg = svgs.get(name)
    if not svg or not HAS_GTK:
        return None
    try:
        loader = GdkPixbuf.PixbufLoader.new_with_type('svg')
        loader.set_size(size, size)
        loader.write((svg % fg).encode())
        loader.close()
        return loader.get_pixbuf()
    except Exception:
        return None


POWER = [
    ('Lock', 'lock', ['loginctl', 'lock-session']),
    ('Log out', 'logout', ['xfce4-session-logout', '--logout']),
    ('Sleep', 'sleep', ['systemctl', 'suspend']),
    ('Restart', 'restart', ['systemctl', 'reboot']),
    ('Shut Down', 'shutdown', ['systemctl', 'poweroff']),
]
# Question and consequence shown before the action runs. Lock loses nothing, so it has no entry.
POWER_CONFIRM = {
    'logout': ('Log out now?', 'Open apps will close. Save your work first.'),
    'sleep': ('Put the computer to sleep?', 'Open apps stay as they are.'),
    'restart': ('Restart now?', 'Open apps will close. Save your work first.'),
    'shutdown': ('Shut down now?', 'Open apps will close. Save your work first.'),
}
CONFIRM_ARM_MS = 400    # a double click on a power button must not confirm it as well


def _normalize_conf(c):
    if not isinstance(c, dict):
        c = {}
    if not isinstance(c.get('pinned'), list):
        c['pinned'] = list(DEFAULT_PINNED)
    if not isinstance(c.get('recent'), list):
        c['recent'] = []
    if not isinstance(c.get('recent_apps'), dict):
        c['recent_apps'] = {}
    if not isinstance(c.get('recent_files'), dict):
        c['recent_files'] = {}
    if not isinstance(c.get('recent_hidden'), dict):
        c['recent_hidden'] = {}
    return c


def load_conf(conf_path=None):
    path = Path(conf_path) if conf_path is not None else CONF
    if path.exists():
        try:
            return _normalize_conf(json.loads(path.read_text()))
        except Exception:
            pass
    return _normalize_conf({})


def save_conf(conf, conf_path=None):
    path = Path(conf_path) if conf_path is not None else CONF
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix('.tmp')
    tmp.write_text(json.dumps(conf, ensure_ascii=False, indent=2))
    os.replace(tmp, path)


def _exec_basename(exec_str):
    if not exec_str:
        return ''
    try:
        tokens = shlex.split(exec_str)
    except Exception:
        tokens = exec_str.split()
    i = 0
    while i < len(tokens):
        tok = tokens[i]
        base = os.path.basename(tok)
        if base == 'env' or ('=' in tok and not tok.startswith('/')):
            i += 1
            continue
        if base in ('flatpak', 'snap') and i + 1 < len(tokens) and tokens[i + 1] == 'run':
            i += 2
            while i < len(tokens) and tokens[i].startswith('-'):
                i += 1
            if i < len(tokens):
                return os.path.basename(tokens[i])
            break
        if tok.startswith('%'):
            i += 1
            continue
        return base
    return ''


def _parse_iso_ts(val):
    if not val:
        return 0.0
    try:
        s = val.strip()
        if s.endswith('Z'):
            s = s[:-1] + '+00:00'
        dt = datetime.fromisoformat(s)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt.timestamp()
    except Exception:
        return 0.0


def format_relative_time(ts, now=None, reason='used'):
    if reason == 'added':
        return 'Recently added'
    if not ts or ts <= 0:
        return 'Recently used'
    now = time.time() if now is None else float(now)
    delta = max(0.0, now - float(ts))
    if delta < 60:
        return 'Just now'
    if delta < 3600:
        return f'{int(delta // 60)}m ago'
    dt = datetime.fromtimestamp(float(ts))
    dt_now = datetime.fromtimestamp(now)
    day_diff = (dt_now.date() - dt.date()).days
    if delta < 86400 and (day_diff == 0 or delta < 12 * 3600):
        return f'{int(delta // 3600)}h ago'
    if day_diff == 1:
        return 'Yesterday'
    if 1 < day_diff < 7:
        return dt.strftime('%A')
    if dt.year == dt_now.year:
        return f'{dt.strftime("%b")} {dt.day}'
    return f'{dt.strftime("%b")} {dt.day}, {dt.year}'


def _is_hidden_or_temp_path(path_str):
    if not path_str:
        return True
    p = Path(path_str)
    if any(path_str.startswith(pref) or path_str == pref.rstrip('/') for pref in TEMP_PREFIXES):
        return True
    if p.suffix.lower() == '.desktop':
        return True
    for part in p.parts:
        if part.startswith('.') and part not in ('.', '..'):
            return True
    return False


def default_xbel_paths():
    paths = []
    xdg_data = os.environ.get('XDG_DATA_HOME')
    if xdg_data:
        paths.append(Path(xdg_data) / 'recently-used.xbel')
    home_xbel = Path.home() / '.local/share/recently-used.xbel'
    if home_xbel not in paths:
        paths.append(home_xbel)
    return paths


def parse_xbel(xbel_paths=None):
    """Parse freedesktop recently-used.xbel into recent files and app activity records."""
    paths = default_xbel_paths() if xbel_paths is None else [Path(p) for p in xbel_paths]
    files = {}
    app_events = []
    for xp in paths:
        if not xp.is_file():
            continue
        try:
            tree = ET.parse(str(xp))
            root = tree.getroot()
        except Exception:
            continue
        for bm in root.iter():
            if not bm.tag.endswith('bookmark'):
                continue
            href = bm.attrib.get('href', '')
            if not href.startswith('file://'):
                continue
            parsed = urlparse(href)
            if parsed.netloc and parsed.netloc not in ('', 'localhost'):
                continue
            fpath = unquote(parsed.path)
            if not fpath:
                continue
            ts = max(
                _parse_iso_ts(bm.attrib.get('visited')),
                _parse_iso_ts(bm.attrib.get('modified')),
                _parse_iso_ts(bm.attrib.get('added')),
            )
            mime = ''
            for elem in bm.iter():
                if elem.tag.endswith('mime-type'):
                    mime = elem.attrib.get('type', '') or mime
                elif elem.tag.endswith('application'):
                    app_ts = _parse_iso_ts(elem.attrib.get('modified')) or ts
                    if app_ts > ts:
                        ts = app_ts
                    aname = (elem.attrib.get('name') or '').strip()
                    aexec = (elem.attrib.get('exec') or '').strip().strip("'\"")
                    if aname or aexec:
                        app_events.append({'name': aname, 'exec': aexec, 'ts': app_ts})
            if _is_hidden_or_temp_path(fpath) or not os.path.exists(fpath):
                continue
            try:
                canon = str(Path(fpath).resolve())
            except Exception:
                canon = fpath
            if not mime:
                mime = 'inode/directory' if os.path.isdir(canon) else (mimetypes.guess_type(canon)[0] or 'application/octet-stream')
            prev = files.get(canon)
            if not prev or ts > prev['ts']:
                files[canon] = {'path': canon, 'ts': ts, 'mime': mime}
    return files, app_events


def whisker_recent():
    # Find the whiskermenu plugin id dynamically (portable across XFCE panel layouts).
    try:
        r = subprocess.run(['xfconf-query', '-c', 'xfce4-panel', '-lv'], capture_output=True, text=True, timeout=2)
        if r.returncode != 0:
            return []
        plugin_id = None
        for line in r.stdout.splitlines():
            line = line.strip()
            if line.endswith('whiskermenu') and '/plugins/plugin-' in line:
                plugin_id = line.split()[0].rsplit('-', 1)[-1]
                break
        if not plugin_id:
            return []
        r = subprocess.run(
            ['xfconf-query', '-c', 'xfce4-panel', '-p', f'/plugins/plugin-{plugin_id}/recent'],
            capture_output=True, text=True, timeout=2,
        )
        if r.returncode != 0:
            return []
        out = r.stdout.strip()
        items = []
        for part in out.replace('[', '\n').replace(']', '\n').replace(',', '\n').splitlines():
            part = part.strip().strip('"').strip("'")
            if part.endswith('.desktop.desktop'):
                part = part[:-8]
            if part.endswith('.desktop'):
                items.append(part)
        return items
    except Exception:
        return []


def iter_desktops(app_dirs=None):
    seen = set()
    for d in (APP_DIRS if app_dirs is None else [Path(x) for x in app_dirs]):
        if not d.is_dir():
            continue
        for p in sorted(d.glob('*.desktop')):
            if p.name in seen:
                continue
            seen.add(p.name)
            yield p


def _has_key(k, group, key):
    try:
        keys = k.get_keys(group)
        if isinstance(keys, tuple):
            keys = keys[0]
        return key in keys
    except Exception:
        return False


def _parse_desktop_file(p):
    if HAS_GTK and GLib is not None:
        k = GLib.KeyFile()
        k.load_from_file(str(p), GLib.KeyFileFlags.NONE)
        if _has_key(k, 'Desktop Entry', 'Type') and k.get_string('Desktop Entry', 'Type') not in ('Application',):
            return None
        for flag in ('NoDisplay', 'Hidden'):
            try:
                if k.get_boolean('Desktop Entry', flag):
                    return None
            except Exception:
                pass
        try:
            name = k.get_locale_string('Desktop Entry', 'Name') or p.stem
        except Exception:
            name = p.stem
        try:
            icon = k.get_string('Desktop Entry', 'Icon')
        except Exception:
            icon = 'application-x-executable'
        try:
            cats = k.get_string('Desktop Entry', 'Categories')
        except Exception:
            cats = ''
        try:
            exec_key = k.get_string('Desktop Entry', 'Exec')
        except Exception:
            exec_key = ''
        try:
            wm_class = k.get_string('Desktop Entry', 'StartupWMClass')
        except Exception:
            wm_class = ''
    else:
        cp = configparser.ConfigParser(interpolation=None, strict=False)
        cp.read(str(p), encoding='utf-8')
        if not cp.has_section('Desktop Entry'):
            return None
        sec = cp['Desktop Entry']
        if sec.get('Type', 'Application') != 'Application':
            return None
        if sec.get('NoDisplay', '').lower() == 'true' or sec.get('Hidden', '').lower() == 'true':
            return None
        name = sec.get('Name') or p.stem
        icon = sec.get('Icon') or 'application-x-executable'
        cats = sec.get('Categories') or ''
        exec_key = sec.get('Exec') or ''
        wm_class = sec.get('StartupWMClass') or ''
    if not exec_key:
        return None
    try:
        mtime = p.stat().st_mtime
    except OSError:
        mtime = 0.0
    return {
        'id': p.name,
        'name': name,
        'icon': icon,
        'path': str(p),
        'cats': cats,
        'wm_class': wm_class,
        'exec_bin': _exec_basename(exec_key),
        'mtime': mtime,
    }


def load_apps(app_dirs=None):
    apps = {}
    for p in iter_desktops(app_dirs):
        try:
            entry = _parse_desktop_file(p)
            if entry:
                apps[p.name] = entry
        except Exception:
            continue
    return apps


def _norm_token(val):
    return (val or '').strip().lower()


def _strip_bin_suffix(tok):
    for suf in ('-stable', '-bin', '-gtk', '-qt'):
        if tok.endswith(suf) and len(tok) > len(suf):
            return tok[:-len(suf)]
    return tok


def match_app(apps, wm_class='', exec_name='', app_name=''):
    """Match an external window class / process binary / XBEL app name to an installed .desktop id."""
    candidates = []
    if wm_class:
        for part in wm_class.split('.'):
            t = _norm_token(part)
            if t:
                candidates.append(t)
    if exec_name:
        eb = _norm_token(_exec_basename(exec_name))
        if eb:
            candidates.append(eb)
            stripped = _strip_bin_suffix(eb)
            if stripped != eb:
                candidates.append(stripped)
    an = _norm_token(app_name)
    if an:
        if an.endswith('.desktop') and an in apps:
            return an
        candidates.append(an)

    if any(c in IGNORED_WINDOW_CLASSES for c in candidates):
        return None
    if not candidates:
        return None

    # 1. Exact StartupWMClass or desktop id / stem match
    for app_id, app in apps.items():
        stem = app_id[:-8].lower() if app_id.lower().endswith('.desktop') else app_id.lower()
        wmc = _norm_token(app.get('wm_class'))
        if wmc and wmc in candidates:
            return app_id
        if app_id.lower() in candidates or stem in candidates:
            return app_id
        # handle reverse-DNS desktop IDs like org.xfce.mousepad.desktop -> mousepad
        if '.' in stem and stem.rsplit('.', 1)[-1] in candidates:
            return app_id

    # 2. Exact Exec binary match (or stripped -stable/-bin suffix)
    for app_id, app in apps.items():
        eb = _norm_token(app.get('exec_bin'))
        if not eb:
            continue
        if eb in candidates or _strip_bin_suffix(eb) in candidates:
            return app_id

    # 3. Exact display Name match
    if an:
        for app_id, app in apps.items():
            if _norm_token(app.get('name')) == an:
                return app_id
    return None


def _proc_start_time(pid, btime=None, clk_tck=None):
    try:
        if btime is None:
            with open('/proc/stat', 'r', encoding='utf-8') as f:
                for line in f:
                    if line.startswith('btime '):
                        btime = int(line.split()[1])
                        break
        if btime is None:
            return 0.0
        if clk_tck is None:
            clk_tck = os.sysconf('SC_CLK_TCK')
        raw = Path(f'/proc/{int(pid)}/stat').read_text()
        fields = raw[raw.rfind(')') + 2:].split()
        return float(btime) + int(fields[19]) / float(clk_tck)
    except Exception:
        return 0.0


def _proc_comm(pid):
    try:
        return Path(f'/proc/{int(pid)}/comm').read_text().strip()
    except Exception:
        return ''


def detect_running_apps(apps, wmctrl_output=None):
    """Detect currently open user GUI windows so apps launched outside Start appear in Recent."""
    if wmctrl_output is None:
        try:
            r = subprocess.run(['wmctrl', '-lpx'], capture_output=True, text=True, timeout=1.5)
            if r.returncode != 0:
                return {}
            wmctrl_output = r.stdout
        except Exception:
            return {}
    found = {}
    btime = None
    clk_tck = None
    try:
        with open('/proc/stat', 'r', encoding='utf-8') as f:
            for line in f:
                if line.startswith('btime '):
                    btime = int(line.split()[1])
                    break
        clk_tck = os.sysconf('SC_CLK_TCK')
    except Exception:
        pass
    now = time.time()
    for line in wmctrl_output.splitlines():
        parts = line.split(None, 5)
        if len(parts) < 5:
            continue
        _wid, desktop, pid_str, wm_class = parts[0], parts[1], parts[2], parts[3]
        if desktop == '-1':
            continue
        try:
            pid = int(pid_str)
        except ValueError:
            pid = 0
        comm = _proc_comm(pid) if pid > 0 else ''
        app_id = match_app(apps, wm_class=wm_class, exec_name=comm)
        if not app_id:
            continue
        ts = _proc_start_time(pid, btime=btime, clk_tck=clk_tck) if pid > 0 else 0.0
        if ts <= 0 or ts > now + 60:
            ts = now
        if app_id not in found or ts > found[app_id]:
            found[app_id] = ts
    return found


def recent_added_apps(apps, now=None, days=RECENT_ADDED_DAYS, bulk_limit=RECENT_ADDED_BULK_LIMIT):
    """Return newly installed apps (within `days`), ignoring bulk OS install/upgrade batches."""
    now = time.time() if now is None else float(now)
    cutoff = now - days * 86400
    candidates = []
    buckets = {}
    for app_id, app in apps.items():
        mtime = float(app.get('mtime') or 0.0)
        if mtime <= 0 or mtime < cutoff or mtime > now + 300:
            continue
        bucket = int(mtime // 120)
        buckets[bucket] = buckets.get(bucket, 0) + 1
        candidates.append((app_id, mtime, bucket))
    result = [
        (app_id, mtime)
        for app_id, mtime, bucket in candidates
        if buckets.get(bucket, 0) <= bulk_limit
    ]
    result.sort(key=lambda x: x[1], reverse=True)
    return result


def record_app_launch(conf, app_id, now=None):
    now = time.time() if now is None else float(now)
    conf = _normalize_conf(conf)
    rec = [app_id] + [x for x in conf.get('recent', []) if x != app_id]
    conf['recent'] = rec[:RECENT_STORED_MAX]
    prev = conf['recent_apps'].get(app_id)
    prev_count = int(prev.get('count', 0)) if isinstance(prev, dict) else 0
    prev_ts = float(prev.get('ts', 0.0)) if isinstance(prev, dict) else 0.0
    conf['recent_apps'][app_id] = {'ts': max(now, prev_ts), 'count': prev_count + 1}
    hidden = conf['recent_hidden']
    hkey = f'app:{app_id}'
    if hkey in hidden and hidden[hkey] <= now:
        hidden.pop(hkey, None)
    _trim_recent_maps(conf)
    return conf


def record_file_open(conf, path, mime='', now=None):
    now = time.time() if now is None else float(now)
    conf = _normalize_conf(conf)
    try:
        canon = str(Path(path).resolve())
    except Exception:
        canon = str(path)
    prev = conf['recent_files'].get(canon)
    prev_ts = float(prev.get('ts', 0.0)) if isinstance(prev, dict) else 0.0
    prev_mime = prev.get('mime', '') if isinstance(prev, dict) else ''
    conf['recent_files'][canon] = {'ts': max(now, prev_ts), 'mime': mime or prev_mime}
    hidden = conf['recent_hidden']
    hkey = f'file:{canon}'
    if hkey in hidden and hidden[hkey] <= now:
        hidden.pop(hkey, None)
    _trim_recent_maps(conf)
    return conf


def hide_recent_item(conf, item, now=None):
    now = time.time() if now is None else float(now)
    conf = _normalize_conf(conf)
    key = item['key']
    conf['recent_hidden'][key] = now
    if item['kind'] == 'app':
        app_id = item['id']
        conf['recent'] = [x for x in conf.get('recent', []) if x != app_id]
        conf['recent_apps'].pop(app_id, None)
    elif item['kind'] == 'file':
        conf['recent_files'].pop(item['path'], None)
    return conf


def _trim_recent_maps(conf):
    for field in ('recent_apps', 'recent_files'):
        m = conf.get(field)
        if isinstance(m, dict) and len(m) > RECENT_STORED_MAX:
            ordered = sorted(
                m.items(),
                key=lambda kv: float(kv[1].get('ts', 0.0)) if isinstance(kv[1], dict) else 0.0,
                reverse=True,
            )
            conf[field] = dict(ordered[:RECENT_STORED_MAX])


def sync_recent_state(conf, apps, xbel_paths=None, running_apps=None, whisker_ids=None):
    """Merge live signals (XBEL files/apps, open windows, Whisker) into conf. Returns (changed, xbel_files)."""
    conf = _normalize_conf(conf)
    changed = False

    xbel_files, xbel_app_events = parse_xbel(xbel_paths)

    # Prune deleted files and uninstalled apps from stored maps (just like Windows).
    for fp in list(conf['recent_files'].keys()):
        if _is_hidden_or_temp_path(fp) or not os.path.exists(fp):
            conf['recent_files'].pop(fp, None)
            changed = True
    for aid in list(conf['recent_apps'].keys()):
        if aid not in apps:
            conf['recent_apps'].pop(aid, None)
            changed = True
    cleaned_legacy = [aid for aid in conf['recent'] if aid in apps]
    if cleaned_legacy != conf['recent']:
        conf['recent'] = cleaned_legacy
        changed = True

    def _note_app(app_id, ts):
        nonlocal changed
        if not app_id or app_id not in apps or ts <= 0:
            return
        hidden_ts = float(conf['recent_hidden'].get(f'app:{app_id}', 0.0))
        if ts <= hidden_ts:
            return
        prev = conf['recent_apps'].get(app_id)
        prev_ts = float(prev.get('ts', 0.0)) if isinstance(prev, dict) else 0.0
        prev_count = int(prev.get('count', 0)) if isinstance(prev, dict) else 0
        if ts > prev_ts + 1.0:
            conf['recent_apps'][app_id] = {'ts': ts, 'count': max(1, prev_count)}
            changed = True

    # Apps recorded in XBEL bookmarks (apps that opened/saved files)
    for ev in xbel_app_events:
        aid = match_app(apps, exec_name=ev.get('exec', ''), app_name=ev.get('name', ''))
        if aid:
            _note_app(aid, float(ev.get('ts') or 0.0))

    # Currently running GUI windows (apps launched from panel, desktop, terminal, etc.)
    if running_apps is None:
        running_apps = detect_running_apps(apps)
    for aid, ts in running_apps.items():
        _note_app(aid, float(ts))

    # Legacy Whisker menu recent list
    if whisker_ids is None:
        whisker_ids = whisker_recent()
    for aid in whisker_ids:
        if aid in apps and aid not in conf['recent']:
            hidden_ts = float(conf['recent_hidden'].get(f'app:{aid}', 0.0))
            if hidden_ts <= 0:
                conf['recent'].append(aid)
                changed = True

    if changed:
        _trim_recent_maps(conf)
    return changed, xbel_files


def build_recent_items(conf, apps, xbel_files=None, now=None, limit=RECENT_EXPANDED_LIMIT):
    """Build unified Windows-11-style Recent list (recent files, used apps, recently added apps)."""
    now = time.time() if now is None else float(now)
    conf = _normalize_conf(conf)
    hidden = conf.get('recent_hidden', {})
    by_key = {}

    def _put(item):
        key = item['key']
        h_ts = float(hidden.get(key, 0.0))
        if h_ts > 0 and item['ts'] <= h_ts:
            return
        prev = by_key.get(key)
        if not prev or item['ts'] > prev['ts']:
            by_key[key] = item

    # 1. Recently opened files (XBEL + Start-opened file log)
    all_files = {}
    if xbel_files:
        for fp, info in xbel_files.items():
            all_files[fp] = {'path': fp, 'ts': float(info.get('ts', 0.0)), 'mime': info.get('mime', '')}
    for fp, info in conf.get('recent_files', {}).items():
        if _is_hidden_or_temp_path(fp) or not os.path.exists(fp):
            continue
        ts = float(info.get('ts', 0.0)) if isinstance(info, dict) else 0.0
        mime = info.get('mime', '') if isinstance(info, dict) else ''
        prev = all_files.get(fp)
        if not prev or ts > prev['ts']:
            all_files[fp] = {'path': fp, 'ts': ts, 'mime': mime or (prev['mime'] if prev else '')}
    for fp, info in all_files.items():
        p = Path(fp)
        mime = info['mime'] or ('inode/directory' if p.is_dir() else (mimetypes.guess_type(fp)[0] or 'application/octet-stream'))
        _put({
            'kind': 'file',
            'key': f'file:{fp}',
            'path': fp,
            'name': p.name or fp,
            'parent': p.parent.name if p.parent.name else str(p.parent),
            'mime': mime,
            'ts': info['ts'],
            'reason': 'used',
        })

    # 2. Recently used apps (timestamped map + legacy ordered list)
    used_app_ts = {}
    for aid, info in conf.get('recent_apps', {}).items():
        if aid not in apps:
            continue
        ts = float(info.get('ts', 0.0)) if isinstance(info, dict) else 0.0
        used_app_ts[aid] = ts
        app = apps[aid]
        _put({
            'kind': 'app',
            'key': f'app:{aid}',
            'id': aid,
            'app': app,
            'name': app['name'],
            'icon': app.get('icon'),
            'ts': ts,
            'reason': 'used',
        })

    legacy_list = conf.get('recent', [])
    for idx, aid in enumerate(legacy_list):
        if aid not in apps or aid in used_app_ts:
            continue
        app = apps[aid]
        # Give legacy entries without timestamps a small positive ordering key below real timestamps
        _put({
            'kind': 'app',
            'key': f'app:{aid}',
            'id': aid,
            'app': app,
            'name': app['name'],
            'icon': app.get('icon'),
            'ts': float(max(0, len(legacy_list) - idx)) * 1e-4,
            'reason': 'legacy',
        })

    # 3. Recently added (newly installed) apps that haven't been launched yet since install
    added_count = 0
    for aid, mtime in recent_added_apps(apps, now=now):
        if added_count >= RECENT_ADDED_MAX:
            break
        if used_app_ts.get(aid, 0.0) >= mtime:
            continue
        h_ts = float(hidden.get(f'app:{aid}', 0.0))
        if h_ts >= mtime:
            continue
        app = apps[aid]
        _put({
            'kind': 'app',
            'key': f'app:{aid}',
            'id': aid,
            'app': app,
            'name': app['name'],
            'icon': app.get('icon'),
            'ts': mtime,
            'reason': 'added',
        })
        added_count += 1

    # Deduplicate apps that share the exact same display name, keeping the newest entry
    items = sorted(by_key.values(), key=lambda it: it['ts'], reverse=True)
    deduped = []
    seen_app_names = set()
    for it in items:
        if it['kind'] == 'app':
            nk = it['name'].strip().lower()
            if nk in seen_app_names:
                continue
            seen_app_names.add(nk)
        deduped.append(it)
        if len(deduped) >= limit:
            break

    # Compute Windows-style subtitle (disambiguate duplicate file names with parent folder)
    fname_counts = {}
    for it in deduped:
        if it['kind'] == 'file':
            fn = it['name'].lower()
            fname_counts[fn] = fname_counts.get(fn, 0) + 1
    for it in deduped:
        if it['reason'] == 'legacy':
            sub = 'Recently used'
        else:
            sub = format_relative_time(it['ts'], now=now, reason=it['reason'])
        if it['kind'] == 'file' and fname_counts.get(it['name'].lower(), 0) > 1 and it.get('parent'):
            sub = f'{sub} · {it["parent"]}'
        it['subtitle'] = sub

    return deduped


def _fg_hex(widget):
    try:
        ctx = widget.get_style_context()
        ok, col = ctx.lookup_color('theme_fg_color')
        if ok:
            r, g, b = int(col.red * 255), int(col.green * 255), int(col.blue * 255)
            return '#%02x%02x%02x' % (r, g, b)
    except Exception:
        pass
    return '#e5e7eb'


def icon_pixbuf(name, size, fg_hex=None):
    if not HAS_GTK:
        return None
    theme = Gtk.IconTheme.get_default()
    if not name:
        name = 'application-x-executable'
    if os.path.isabs(name) and os.path.exists(name):
        try:
            return GdkPixbuf.Pixbuf.new_from_file_at_scale(name, size, size, True)
        except Exception:
            pass
    try:
        info = theme.lookup_icon(name, size, Gtk.IconLookupFlags.FORCE_SIZE)
        if info:
            fn = info.get_filename() or ''
            # easyset monochrome icons are dark grey; recolor to theme fg for dark/light contrast
            if fg_hex and fn.endswith('.svg') and '/easylinux/' in fn:
                try:
                    svg = Path(fn).read_text()
                    svg2 = re.sub(r'stroke="[^"]+"', f'stroke="{fg_hex}"', svg)
                    svg2 = re.sub(r'fill="(?!none)[^"]+"', f'fill="{fg_hex}"', svg2)
                    if svg2 != svg:
                        loader = GdkPixbuf.PixbufLoader.new_with_type('svg')
                        loader.set_size(size, size)
                        loader.write(svg2.encode())
                        loader.close()
                        pb = loader.get_pixbuf()
                        if pb:
                            return pb
                except Exception:
                    pass
            # for symbolic icons, render with theme fg color for contrast
            if fg_hex and str(name).endswith('-symbolic'):
                try:
                    m = re.match(r'#?([0-9a-fA-F]{6})', fg_hex)
                    if m:
                        h = m.group(1)
                        fg = Gdk.RGBA(int(h[0:2], 16) / 255, int(h[2:4], 16) / 255, int(h[4:6], 16) / 255, 1)
                        res = info.load_symbolic(fg, None, None, None)
                        pb = res[0] if isinstance(res, tuple) else res
                        if pb:
                            return pb
                except Exception:
                    pass
            return info.load_icon()
    except Exception:
        pass
    try:
        return theme.load_icon('application-x-executable', size, Gtk.IconLookupFlags.FORCE_SIZE)
    except Exception:
        return None


def file_icon_pixbuf(path, mime, size, fg_hex=None):
    if not HAS_GTK:
        return None
    theme = Gtk.IconTheme.get_default()
    is_dir = os.path.isdir(path)
    try:
        gicon = Gio.ThemedIcon.new('folder') if is_dir else Gio.content_type_get_icon(mime or 'application/octet-stream')
        info = theme.lookup_by_gicon(gicon, size, Gtk.IconLookupFlags.FORCE_SIZE)
        if info:
            return info.load_icon()
    except Exception:
        pass
    return icon_pixbuf('folder' if is_dir else 'text-x-generic', size, fg_hex)


# ---- Pin to taskbar: the taskbar is the XFCE panel, an app is pinned as a "launcher" panel plugin ----

def _xfconf(*args):
    r = subprocess.run(['xfconf-query', '-c', 'xfce4-panel', *args], capture_output=True, text=True, timeout=5)
    return r.returncode, r.stdout


def parse_xfconf_ints(text):
    """Values of an xfconf int array as printed by xfconf-query (one number per line)."""
    return [int(x) for x in re.findall(r'^(\d+)$', text, re.M)]


def parse_xfconf_strings(text):
    """Values of an xfconf string array: every line after the 'Value is an array' header."""
    lines = [ln for ln in text.splitlines() if ln.strip()]
    if lines and lines[0].startswith('Value is an array'):
        return lines[1:]
    return lines[:1]


def insert_before(ids, new_id, anchor):
    """ids with new_id put just before anchor (at the start when anchor is missing)."""
    out = [i for i in ids if i != new_id]
    pos = out.index(anchor) if anchor in out else 0
    return out[:pos] + [new_id] + out[pos:]


def _taskbar_panel():
    """(panel path, plugin ids, tasklist plugin id) of the panel that holds the window list."""
    rc, out = _xfconf('-l')
    panels = sorted(set(re.findall(r'^(/panels/panel-\d+)/plugin-ids$', out, re.M)))
    for panel in panels:
        ids = parse_xfconf_ints(_xfconf('-p', panel + '/plugin-ids')[1])
        for i in ids:
            if _xfconf('-p', '/plugins/plugin-%d' % i)[1].strip() == 'tasklist':
                return panel, ids, i
    if panels:
        return panels[0], parse_xfconf_ints(_xfconf('-p', panels[0] + '/plugin-ids')[1]), None
    return None, [], None


def _launcher_dir(plugin_id):
    return Path(os.environ.get('XDG_CONFIG_HOME', Path.home() / '.config')) / 'xfce4/panel' / ('launcher-%d' % plugin_id)


def taskbar_launchers(app_id):
    """Plugin ids of the panel launchers that hold the desktop file app_id."""
    found = []
    _panel, ids, _tl = _taskbar_panel()
    for i in ids:
        if _xfconf('-p', '/plugins/plugin-%d' % i)[1].strip() != 'launcher':
            continue
        rc, out = _xfconf('-p', '/plugins/plugin-%d/items' % i)
        if rc == 0 and app_id in parse_xfconf_strings(out):
            found.append(i)
    return found


# With the docklike taskbar (docklike-taskbar.sh) pins live in its own file, not in launcher plugins.
def _docklike_id():
    _panel, ids, _tl = _taskbar_panel()
    for i in ids:
        if _xfconf('-p', '/plugins/plugin-%d' % i)[1].strip() == 'docklike':
            return i
    return None


def _docklike_rc(plugin_id):
    return Path(os.environ.get('XDG_CONFIG_HOME', Path.home() / '.config')) / 'xfce4/panel' / ('docklike-%d.rc' % plugin_id)


def docklike_pinned(plugin_id):
    cfg = configparser.ConfigParser(interpolation=None, delimiters=('=',))
    cfg.optionxform = str
    cfg.read(_docklike_rc(plugin_id))
    return [x for x in cfg.get('user', 'pinned', fallback='').split(';') if x]


def docklike_set_pinned(plugin_id, pinned):
    rc = _docklike_rc(plugin_id)
    cfg = configparser.ConfigParser(interpolation=None, delimiters=('=',))
    cfg.optionxform = str
    cfg.read(rc)
    if not cfg.has_section('user'):
        cfg.add_section('user')
    cfg.set('user', 'pinned', ''.join(x + ';' for x in pinned))
    rc.parent.mkdir(parents=True, exist_ok=True)
    with open(rc, 'w') as f:
        cfg.write(f, space_around_delimiters=False)
    if os.environ.get('ES_NO_RESTART') or os.environ.get('ES_TEST'):
        return
    # end the running plugin without letting it save its old list over ours, then reload
    subprocess.run(['pkill', '-9', '-f', r'libdocklike\.so %d ' % plugin_id], check=False)
    _reload_panel()


def _dock_name(app_id):
    return app_id[:-len('.desktop')] if app_id.endswith('.desktop') else app_id


def is_pinned_to_taskbar(app_id):
    try:
        dock = _docklike_id()
        if dock is not None:
            return _dock_name(app_id).lower() in (x.lower() for x in docklike_pinned(dock))
        return bool(taskbar_launchers(app_id))
    except Exception:
        return False


def _reload_panel():
    """The panel only reads new launcher plugins on a restart (a few hundred ms, the tray reappears)."""
    if os.environ.get('ES_NO_RESTART') or os.environ.get('ES_TEST'):
        return
    try:
        subprocess.Popen(['xfce4-panel', '-r'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
    except Exception:
        pass


def _allow_panel_change():
    """Tell panel-guard.py that this change is ours, so that it does not put the item back."""
    try:
        (Path(os.environ['XDG_RUNTIME_DIR']) / 'easyset-panel-change').touch()
    except (KeyError, OSError):
        pass


def _set_plugin_ids(panel, ids):
    _allow_panel_change()
    args = []
    for i in ids:
        args += ['-t', 'int', '-s', str(i)]
    _xfconf('-p', panel + '/plugin-ids', '--force-array', *args)


def pin_to_taskbar(app):
    """Add the app as a launcher button left of the window list. True on success."""
    dock = _docklike_id()
    if dock is not None:
        if is_pinned_to_taskbar(app['id']):
            return False
        docklike_set_pinned(dock, docklike_pinned(dock) + [_dock_name(app['id'])])
        return True
    panel, ids, tasklist = _taskbar_panel()
    if not panel or taskbar_launchers(app['id']):
        return False
    new_id = max(ids + [0]) + 1
    d = _launcher_dir(new_id)
    d.mkdir(parents=True, exist_ok=True)
    link = d / app['id']
    if link.exists() or link.is_symlink():
        link.unlink()
    os.symlink(app['path'], link)
    _xfconf('-p', '/plugins/plugin-%d' % new_id, '-n', '-t', 'string', '-s', 'launcher')
    _xfconf('-p', '/plugins/plugin-%d/items' % new_id, '-n', '-a', '-t', 'string', '-s', app['id'])
    _set_plugin_ids(panel, insert_before(ids, new_id, tasklist))
    _reload_panel()
    return True


def unpin_from_taskbar(app_id):
    """Remove the app's launcher button from the panel. True when one was removed."""
    dock = _docklike_id()
    if dock is not None:
        if not is_pinned_to_taskbar(app_id):
            return False
        name = _dock_name(app_id).lower()
        docklike_set_pinned(dock, [x for x in docklike_pinned(dock) if x.lower() != name])
        return True
    panel, ids, _tl = _taskbar_panel()
    removed = False
    _allow_panel_change()
    for i in taskbar_launchers(app_id):
        _xfconf('-p', '/plugins/plugin-%d/items' % i, '-r')
        ids = [x for x in ids if x != i]
        _xfconf('-p', '/plugins/plugin-%d' % i, '-r', '-R')
        d = _launcher_dir(i)
        if d.is_dir():
            for f in d.iterdir():
                f.unlink()
            d.rmdir()
        removed = True
    if removed:
        _set_plugin_ids(panel, ids)
        _reload_panel()
    return removed


def fit_menu_geometry(wa_x, wa_y, wa_w, wa_h, w=700, h=620, margin=8, left=16):
    """Bottom-left position and size of the menu, kept inside the work area (above the panel)."""
    w = max(1, min(w, wa_w - 2 * margin))
    h = max(1, min(h, wa_h - 2 * margin))
    x = min(wa_x + left, wa_x + wa_w - w)
    y = wa_y + wa_h - h - margin
    return x, y, w, h


if HAS_GTK:
    class StartMenu(Gtk.Window):
        def __init__(self):
            super().__init__(type=Gtk.WindowType.TOPLEVEL)
            self.set_decorated(False)
            self.set_skip_taskbar_hint(True)
            self.set_skip_pager_hint(True)
            self.set_keep_above(True)
            self.set_type_hint(Gdk.WindowTypeHint.DIALOG)
            self.set_accept_focus(True)
            self.set_focus_on_map(True)
            self.set_resizable(False)
            self.set_keep_above(False)          # do not sit above the panel
            self.set_title('easyset Start')
            self.add_events(Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.FOCUS_CHANGE_MASK)
            self._closing = False
            self._was_active = False
            self._grab_retries = 0
            self._context_menu_open = False
            self._xbel_monitors = []
            self._refresh_timer = None
            self._confirm_cmd = None
            self._confirm_timer = None

            self.apps = load_apps()
            self.conf = load_conf()
            self.xbel_files = {}
            self.recent_items = []
            self.show_all_apps = False
            self.show_more_recent = False

            self._sync_recent(save=True)
            self._watch_xbel()

            self.root_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
            self.root_box.set_name('start-root')
            self.add(self.root_box)

            # search
            top = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
            top.set_name('top-block')
            top.set_margin_top(18); top.set_margin_bottom(8); top.set_margin_start(18); top.set_margin_end(18)
            self.search = Gtk.SearchEntry()
            self.search.set_placeholder_text('Search apps, settings, documents')
            self.search.connect('search-changed', self.on_search)
            top.pack_start(self.search, False, False, 0)
            self.root_box.pack_start(top, False, False, 0)

            # Pinned section
            self.pin_hdr = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
            self.pin_hdr.set_margin_start(22); self.pin_hdr.set_margin_end(22)
            self.pin_hdr.set_margin_top(6); self.pin_hdr.set_margin_bottom(6)
            self.section_label = Gtk.Label(label='Pinned')
            self.section_label.set_xalign(0)
            self.section_label.set_name('section-label')
            self.pin_hdr.pack_start(self.section_label, True, True, 0)
            self.toggle_btn = Gtk.Button(label='All apps >')
            self.toggle_btn.set_relief(Gtk.ReliefStyle.NONE)
            self.toggle_btn.get_style_context().add_class('hdr-btn')
            self.toggle_btn.connect('clicked', self.on_toggle)
            self.pin_hdr.pack_end(self.toggle_btn, False, False, 0)
            self.root_box.pack_start(self.pin_hdr, False, False, 0)

            # app area (pinned / all / search results)
            self.pin_sc = Gtk.ScrolledWindow()
            self.pin_sc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
            self.pin_sc.get_style_context().add_class('app-area')
            self.pin_sc.set_min_content_height(130)
            self.flow = Gtk.FlowBox()
            self.flow.set_valign(Gtk.Align.START)
            self.flow.set_max_children_per_line(6)
            self.flow.set_min_children_per_line(4)
            self.flow.set_selection_mode(Gtk.SelectionMode.NONE)
            self.flow.set_homogeneous(True)
            self.flow.set_column_spacing(6)
            self.flow.set_row_spacing(6)
            self.flow.set_margin_start(18); self.flow.set_margin_end(18); self.flow.set_margin_bottom(6)
            self.pin_sc.add(self.flow)
            self.root_box.pack_start(self.pin_sc, True, True, 0)

            # Recent section (Windows 11 style: 2-column horizontal list with timestamps + More >)
            self.rec_hdr = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
            self.rec_hdr.set_margin_start(22); self.rec_hdr.set_margin_end(22)
            self.rec_hdr.set_margin_top(6); self.rec_hdr.set_margin_bottom(6)
            self.rec_label = Gtk.Label(label='Recent')
            self.rec_label.set_xalign(0)
            self.rec_label.set_name('section-label')
            self.rec_hdr.pack_start(self.rec_label, True, True, 0)
            self.rec_more_btn = Gtk.Button(label='More >')
            self.rec_more_btn.set_relief(Gtk.ReliefStyle.NONE)
            self.rec_more_btn.get_style_context().add_class('hdr-btn')
            self.rec_more_btn.connect('clicked', self.on_toggle_recent)
            self.rec_hdr.pack_end(self.rec_more_btn, False, False, 0)
            self.root_box.pack_start(self.rec_hdr, False, False, 0)

            self.rec_sc = Gtk.ScrolledWindow()
            self.rec_sc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.NEVER)
            self.rec_sc.get_style_context().add_class('app-area')
            self.rec_sc.set_min_content_height(176)
            self.rec_flow = Gtk.FlowBox()
            self.rec_flow.set_valign(Gtk.Align.START)
            self.rec_flow.set_max_children_per_line(2)
            self.rec_flow.set_min_children_per_line(2)
            self.rec_flow.set_selection_mode(Gtk.SelectionMode.NONE)
            self.rec_flow.set_homogeneous(True)
            self.rec_flow.set_column_spacing(8)
            self.rec_flow.set_row_spacing(4)
            self.rec_flow.set_margin_start(18); self.rec_flow.set_margin_end(18); self.rec_flow.set_margin_bottom(8)
            self.rec_sc.add(self.rec_flow)
            self.root_box.pack_start(self.rec_sc, False, False, 0)

            self.rec_empty = Gtk.Label(label='Recent apps and files will appear here')
            self.rec_empty.set_name('rec-empty')
            self.rec_empty.set_margin_top(18); self.rec_empty.set_margin_bottom(24)
            self.root_box.pack_start(self.rec_empty, False, False, 0)

            # bottom power bar
            sep = Gtk.Separator(orientation=Gtk.Orientation.HORIZONTAL)
            self.root_box.pack_start(sep, False, False, 0)
            bottom = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
            bottom.set_name('power-bar')
            bottom.set_margin_top(10); bottom.set_margin_bottom(12); bottom.set_margin_start(18); bottom.set_margin_end(18)
            user = Gtk.Label(label=GLib.get_real_name() or GLib.get_user_name())
            user.set_xalign(0)
            user.set_name('user-label')
            bottom.pack_start(user, True, True, 0)
            for label, icon, cmd in POWER:
                b = Gtk.Button()
                b.set_relief(Gtk.ReliefStyle.NONE)
                b.set_tooltip_text(label)
                fg = _fg_hex(self)
                pb = _power_icon(icon, 18, fg) or icon_pixbuf(icon, 18, fg)
                if pb:
                    img = Gtk.Image.new_from_pixbuf(pb)
                    img.set_pixel_size(18)
                else:
                    img = Gtk.Image.new_from_icon_name('system-shutdown-symbolic', Gtk.IconSize.BUTTON)
                b.add(img)
                b.connect('clicked', self.on_power, label, icon, cmd)
                bottom.pack_end(b, False, False, 0)
            # The confirmation takes the place of the power bar inside the menu: a separate
            # window would take the focus and the pointer grab, which closes the menu.
            self.bottom_stack = Gtk.Stack()
            self.bottom_stack.add_named(bottom, 'power')
            self.bottom_stack.add_named(self._build_confirm_panel(), 'confirm')
            self.root_box.pack_start(self.bottom_stack, False, False, 0)

            self.apply_css()
            self.populate()
            self.connect('map-event', self.on_map)
            self.connect('button-press-event', self.on_button_press)
            self.connect('grab-broken-event', self.on_grab_broken)
            self.connect('key-press-event', self.on_key)
            self.connect('focus-out-event', self.on_focus_out)
            self.connect('notify::is-active', self.on_active_changed)
            self.connect('destroy', lambda *a: self.close_menu())

        def _sync_recent(self, save=False):
            changed, self.xbel_files = sync_recent_state(self.conf, self.apps)
            if save and changed:
                try:
                    save_conf(self.conf)
                except Exception:
                    pass
            self.recent_items = build_recent_items(self.conf, self.apps, xbel_files=self.xbel_files)

        def _watch_xbel(self):
            for xp in default_xbel_paths():
                try:
                    gfile = Gio.File.new_for_path(str(xp))
                    mon = gfile.monitor_file(Gio.FileMonitorFlags.NONE, None)
                    mon.connect('changed', self._on_xbel_changed)
                    self._xbel_monitors.append(mon)
                except Exception:
                    pass

        def _on_xbel_changed(self, *_args):
            if self._closing:
                return
            if self._refresh_timer is not None:
                GLib.source_remove(self._refresh_timer)
            self._refresh_timer = GLib.timeout_add(250, self._do_live_refresh)

        def _do_live_refresh(self):
            self._refresh_timer = None
            if self._closing:
                return False
            self._sync_recent(save=True)
            self.populate()
            return False

        def apply_css(self):
            css = b"""
            #start-root { background: @theme_bg_color; color: @theme_fg_color; border-radius: 12px; border: 1px solid alpha(@borders,0.8); }
            #start-root flowbox, #start-root flowboxchild, #start-root scrolledwindow, #start-root viewport { background: transparent; background-color: transparent; }
            #top-block entry { min-height: 36px; border-radius: 8px; }
            #section-label { font-weight: bold; font-size: 13px; }
            .hdr-btn { font-size: 12px; padding: 2px 8px; border-radius: 6px; background: transparent; box-shadow: none; border: none; }
            .hdr-btn:hover { background: alpha(@theme_selected_bg_color,0.15); }
            #power-bar { padding-top: 2px; background: transparent; }
            #user-label { opacity: 0.9; }
            .app-tile { padding: 10px 6px; border-radius: 8px; min-width: 96px; min-height: 84px; background: transparent; box-shadow: none; border: none; }
            .app-tile:hover { background: alpha(@theme_selected_bg_color,0.15); }
            .app-name { font-size: 11px; }
            .rec-tile { padding: 6px 10px; border-radius: 8px; min-height: 48px; background: transparent; box-shadow: none; border: none; }
            .rec-tile:hover { background: alpha(@theme_selected_bg_color,0.15); }
            .rec-title { font-size: 12px; font-weight: 500; }
            .rec-sub { font-size: 11px; opacity: 0.68; }
            #rec-empty { font-size: 12px; opacity: 0.6; }
            #power-bar button { background: transparent; box-shadow: none; border: none; }
            #power-bar button:hover { background: alpha(@theme_selected_bg_color,0.15); border-radius: 8px; }
            #power-bar button image { color: @theme_fg_color; -gtk-icon-style: symbolic; }
            #confirm-panel { background: alpha(@theme_selected_bg_color,0.12); border-radius: 8px; padding: 8px 12px; }
            #confirm-title { font-weight: bold; font-size: 13px; }
            #confirm-sub { font-size: 11px; opacity: 0.75; }
            .app-area, .app-area viewport { background: transparent; }
            """
            prov = Gtk.CssProvider()
            prov.load_from_data(css)
            screen = Gdk.Screen.get_default()
            Gtk.StyleContext.add_provider_for_screen(screen, prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

        def clear_flow(self):
            for ch in self.flow.get_children():
                self.flow.remove(ch)

        def make_tile(self, app):
            btn = Gtk.Button()
            btn.set_relief(Gtk.ReliefStyle.NONE)
            btn.get_style_context().add_class('app-tile')
            box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            box.set_margin_top(6); box.set_margin_bottom(6); box.set_margin_start(6); box.set_margin_end(6)
            pb = icon_pixbuf(app.get('icon'), 32, _fg_hex(self))
            img = Gtk.Image.new_from_pixbuf(pb) if pb else Gtk.Image.new_from_icon_name('application-x-executable', Gtk.IconSize.DND)
            img.set_pixel_size(32)
            box.pack_start(img, False, False, 0)
            lbl = Gtk.Label(label=app.get('name', ''))
            lbl.set_ellipsize(Pango.EllipsizeMode.END)
            lbl.set_max_width_chars(10)
            lbl.set_lines(2)
            lbl.set_line_wrap(True)
            lbl.set_line_wrap_mode(Pango.WrapMode.WORD_CHAR)
            lbl.set_justify(Gtk.Justification.CENTER)
            lbl.get_style_context().add_class('app-name')
            box.pack_start(lbl, False, False, 0)
            btn.add(box)
            btn.connect('clicked', lambda *_: self.launch(app))
            btn.connect('button-press-event', self._on_app_tile_button, app)
            return btn

        def make_recent_tile(self, item):
            btn = Gtk.Button()
            btn.set_relief(Gtk.ReliefStyle.NONE)
            btn.get_style_context().add_class('rec-tile')
            btn.set_tooltip_text(item['path'] if item['kind'] == 'file' else item['name'])

            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            row.set_valign(Gtk.Align.CENTER)
            fg = _fg_hex(self)
            if item['kind'] == 'file':
                pb = file_icon_pixbuf(item['path'], item.get('mime', ''), 28, fg)
            else:
                pb = icon_pixbuf(item.get('icon'), 28, fg)
            img = Gtk.Image.new_from_pixbuf(pb) if pb else Gtk.Image.new_from_icon_name('text-x-generic', Gtk.IconSize.LARGE_TOOLBAR)
            img.set_pixel_size(28)
            row.pack_start(img, False, False, 0)

            text_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
            text_box.set_valign(Gtk.Align.CENTER)
            title = Gtk.Label(label=item['name'])
            title.set_xalign(0)
            title.set_ellipsize(Pango.EllipsizeMode.END)
            title.set_max_width_chars(28)
            title.get_style_context().add_class('rec-title')
            text_box.pack_start(title, False, False, 0)

            sub = Gtk.Label(label=item.get('subtitle', ''))
            sub.set_xalign(0)
            sub.set_ellipsize(Pango.EllipsizeMode.END)
            sub.set_max_width_chars(28)
            sub.get_style_context().add_class('rec-sub')
            text_box.pack_start(sub, False, False, 0)

            row.pack_start(text_box, True, True, 0)
            btn.add(row)
            btn.connect('clicked', lambda *_: self.open_recent_item(item))
            btn.connect('button-press-event', self._on_recent_tile_button, item)
            return btn

        def _popup_context_menu(self, menu, event):
            self._context_menu_open = True
            try:
                display = self.get_display()
                seat = display.get_default_seat() if display else None
                if seat:
                    seat.ungrab()
            except Exception:
                pass
            menu.connect('deactivate', lambda *_: GLib.idle_add(self._on_context_menu_closed))
            menu.show_all()
            menu.popup_at_pointer(event)

        def _on_context_menu_closed(self):
            self._context_menu_open = False
            if not self._closing:
                self.present_with_time(Gdk.CURRENT_TIME)
                self._grab_retries = 0
                self._grab_pointer()
            return False

        def _on_app_tile_button(self, _btn, event, app):
            if event.button != 3:
                return False
            menu = Gtk.Menu()
            open_mi = Gtk.MenuItem(label='Open')
            open_mi.connect('activate', lambda *_: self.launch(app))
            menu.append(open_mi)
            pinned = self.conf.get('pinned', [])
            if app['id'] in pinned:
                pin_mi = Gtk.MenuItem(label='Unpin from Start')
                pin_mi.connect('activate', lambda *_: self._toggle_pin(app['id'], False))
            else:
                pin_mi = Gtk.MenuItem(label='Pin to Start')
                pin_mi.connect('activate', lambda *_: self._toggle_pin(app['id'], True))
            menu.append(pin_mi)
            menu.append(self._taskbar_menu_item(app))
            self._popup_context_menu(menu, event)
            return True

        def _taskbar_menu_item(self, app):
            if is_pinned_to_taskbar(app['id']):
                mi = Gtk.MenuItem(label='Unpin from taskbar')
                mi.connect('activate', lambda *_: unpin_from_taskbar(app['id']))
            else:
                mi = Gtk.MenuItem(label='Pin to taskbar')
                mi.connect('activate', lambda *_: pin_to_taskbar(app))
            return mi

        def _on_recent_tile_button(self, _btn, event, item):
            if event.button != 3:
                return False
            menu = Gtk.Menu()
            open_mi = Gtk.MenuItem(label='Open')
            open_mi.connect('activate', lambda *_: self.open_recent_item(item))
            menu.append(open_mi)
            if item['kind'] == 'file':
                loc_mi = Gtk.MenuItem(label='Open file location')
                loc_mi.connect('activate', lambda *_: self.open_file_location(item['path']))
                menu.append(loc_mi)
            else:
                pinned = self.conf.get('pinned', [])
                if item['id'] in pinned:
                    pin_mi = Gtk.MenuItem(label='Unpin from Start')
                    pin_mi.connect('activate', lambda *_: self._toggle_pin(item['id'], False))
                else:
                    pin_mi = Gtk.MenuItem(label='Pin to Start')
                    pin_mi.connect('activate', lambda *_: self._toggle_pin(item['id'], True))
                menu.append(pin_mi)
                if item['id'] in self.apps:
                    menu.append(self._taskbar_menu_item(self.apps[item['id']]))
            rem_mi = Gtk.MenuItem(label='Remove from list')
            rem_mi.connect('activate', lambda *_: self._remove_recent(item))
            menu.append(rem_mi)
            self._popup_context_menu(menu, event)
            return True

        def _toggle_pin(self, app_id, pin):
            pinned = list(self.conf.get('pinned', []))
            if pin and app_id not in pinned:
                pinned.append(app_id)
            elif not pin and app_id in pinned:
                pinned.remove(app_id)
            self.conf['pinned'] = pinned
            try:
                save_conf(self.conf)
            except Exception:
                pass
            self.populate()

        def _remove_recent(self, item):
            hide_recent_item(self.conf, item)
            try:
                save_conf(self.conf)
            except Exception:
                pass
            self.recent_items = build_recent_items(self.conf, self.apps, xbel_files=self.xbel_files)
            if len(self.recent_items) <= RECENT_DEFAULT_LIMIT:
                self.show_more_recent = False
            self.populate()

        def apps_for_view(self):
            q = (self.search.get_text() or '').strip().lower()
            if q:
                items = [a for a in self.apps.values() if q in a['name'].lower() or q in a['id'].lower()]
                return sorted(items, key=lambda a: a['name'].lower())
            if self.show_all_apps:
                return sorted(self.apps.values(), key=lambda a: a['name'].lower())
            items = []
            for id_ in self.conf.get('pinned', DEFAULT_PINNED):
                if id_ in self.apps:
                    items.append(self.apps[id_])
            return items

        def clear_rec(self):
            for ch in self.rec_flow.get_children():
                self.rec_flow.remove(ch)

        def populate(self):
            self.clear_flow()
            self.clear_rec()
            q = (self.search.get_text() or '').strip()
            ql = q.lower()

            if q:
                self.pin_hdr.show_all()
                self.pin_sc.show_all()
                self.section_label.set_text('Results')
                self.toggle_btn.hide()
                for app in self.apps_for_view():
                    self.flow.add(self.make_tile(app))
                self.flow.show_all()

                matching_files = [
                    it for it in self.recent_items
                    if it['kind'] == 'file' and (ql in it['name'].lower() or ql in it['path'].lower())
                ][:RECENT_DEFAULT_LIMIT]
                self.rec_empty.hide()
                if matching_files:
                    self.rec_label.set_text('Recent files')
                    self.rec_more_btn.hide()
                    self.rec_sc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.NEVER)
                    self.root_box.set_child_packing(self.rec_sc, False, False, 0, Gtk.PackType.START)
                    for it in matching_files:
                        self.rec_flow.add(self.make_recent_tile(it))
                    self.rec_hdr.show_all()
                    self.rec_more_btn.hide()
                    self.rec_sc.show_all()
                else:
                    self.rec_hdr.hide()
                    self.rec_sc.hide()
                return

            if self.show_all_apps:
                self.pin_hdr.show_all()
                self.pin_sc.show_all()
                self.section_label.set_text('All apps')
                self.toggle_btn.set_label('< Pinned')
                self.toggle_btn.show()
                for app in self.apps_for_view():
                    self.flow.add(self.make_tile(app))
                self.flow.show_all()
                self.rec_hdr.hide()
                self.rec_sc.hide()
                self.rec_empty.hide()
                return

            if self.show_more_recent:
                self.pin_hdr.hide()
                self.pin_sc.hide()
                self.rec_label.set_text('Recent')
                self.rec_more_btn.set_label('< Back')
                self.rec_hdr.show_all()
                self.rec_sc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
                self.root_box.set_child_packing(self.rec_sc, True, True, 0, Gtk.PackType.START)
                for it in self.recent_items[:RECENT_EXPANDED_LIMIT]:
                    self.rec_flow.add(self.make_recent_tile(it))
                if self.recent_items:
                    self.rec_empty.hide()
                    self.rec_sc.show_all()
                else:
                    self.rec_sc.hide()
                    self.rec_empty.show()
                return

            # Default view: Pinned + Recent (6 items in 2x3 Windows 11 grid)
            self.pin_hdr.show_all()
            self.pin_sc.show_all()
            self.section_label.set_text('Pinned')
            self.toggle_btn.set_label('All apps >')
            self.toggle_btn.show()
            for app in self.apps_for_view():
                self.flow.add(self.make_tile(app))
            self.flow.show_all()

            self.rec_label.set_text('Recent')
            self.rec_more_btn.set_label('More >')
            self.rec_hdr.show_all()
            if len(self.recent_items) > RECENT_DEFAULT_LIMIT:
                self.rec_more_btn.show()
            else:
                self.rec_more_btn.hide()

            self.rec_sc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.NEVER)
            self.root_box.set_child_packing(self.rec_sc, False, False, 0, Gtk.PackType.START)
            if self.recent_items:
                for it in self.recent_items[:RECENT_DEFAULT_LIMIT]:
                    self.rec_flow.add(self.make_recent_tile(it))
                self.rec_empty.hide()
                self.rec_sc.show_all()
            else:
                self.rec_sc.hide()
                self.rec_empty.show()

        def on_search(self, *_):
            self.populate()

        def on_toggle(self, *_):
            self.show_all_apps = not self.show_all_apps
            if self.show_all_apps:
                self.show_more_recent = False
            self.populate()

        def on_toggle_recent(self, *_):
            self.show_more_recent = not self.show_more_recent
            if self.show_more_recent:
                self.show_all_apps = False
            self.populate()

        def close_menu(self):
            if self._closing:
                return
            self._closing = True
            if self._refresh_timer is not None:
                try:
                    GLib.source_remove(self._refresh_timer)
                except Exception:
                    pass
                self._refresh_timer = None
            self.hide_confirm()
            for mon in self._xbel_monitors:
                try:
                    mon.cancel()
                except Exception:
                    pass
            self._xbel_monitors.clear()
            try:
                display = self.get_display()
                seat = display.get_default_seat() if display else None
                if seat:
                    seat.ungrab()
            except Exception:
                pass
            self.hide()
            while Gtk.events_pending():
                Gtk.main_iteration_do(False)
            Gtk.main_quit()

        def _grab_pointer(self):
            if self._closing or self._context_menu_open:
                return False
            gdk_win = self.get_window()
            display = self.get_display()
            seat = display.get_default_seat() if display else None
            if not gdk_win or not seat:
                return False
            status = seat.grab(gdk_win, Gdk.SeatCapabilities.POINTER, True, None, None, None)
            if status == Gdk.GrabStatus.SUCCESS:
                return False
            if self._grab_retries < 15:
                self._grab_retries += 1
                GLib.timeout_add(30, self._grab_pointer)
            return False

        def on_map(self, *_args):
            self.present_with_time(Gdk.CURRENT_TIME)
            self.search.grab_focus()
            self._grab_pointer()
            return False

        def on_button_press(self, _widget, event):
            if self._context_menu_open:
                return False
            wx, wy = self.get_position()
            ww, wh = self.get_size()
            if not (wx <= event.x_root < wx + ww and wy <= event.y_root < wy + wh):
                self.close_menu()
                return True
            return False

        def on_grab_broken(self, _widget, event):
            if self._context_menu_open:
                return False
            # Only dismiss if another application stole the grab (not an internal popup).
            if getattr(event, 'grab_window', None) is None:
                self.close_menu()
            return False

        def on_focus_out(self, _widget, _event):
            if self._context_menu_open:
                return False
            self.close_menu()
            return False

        def on_active_changed(self, *_args):
            if self._context_menu_open:
                return
            if self.is_active():
                self._was_active = True
            elif self._was_active:
                self.close_menu()

        def launch(self, app):
            record_app_launch(self.conf, app['id'])
            try:
                save_conf(self.conf)
            except Exception:
                pass
            self.close_menu()
            try:
                Gio.DesktopAppInfo.new(app['id']).launch([], None)
            except Exception:
                try:
                    subprocess.Popen(['gtk-launch', app['id']])
                except Exception:
                    pass

        def open_recent_item(self, item):
            if item['kind'] == 'app':
                self.launch(item['app'])
                return
            fpath = item['path']
            record_file_open(self.conf, fpath, mime=item.get('mime', ''))
            try:
                save_conf(self.conf)
            except Exception:
                pass
            try:
                uri = Path(fpath).as_uri()
                Gtk.RecentManager.get_default().add_item(uri)
            except Exception:
                uri = None
            self.close_menu()
            try:
                if uri:
                    Gio.AppInfo.launch_default_for_uri(uri, None)
                    return
            except Exception:
                pass
            try:
                subprocess.Popen(['xdg-open', fpath])
            except Exception:
                pass

        def open_file_location(self, fpath):
            parent = str(Path(fpath).parent)
            self.close_menu()
            try:
                Gio.AppInfo.launch_default_for_uri(Path(parent).as_uri(), None)
                return
            except Exception:
                pass
            try:
                subprocess.Popen(['xdg-open', parent])
            except Exception:
                pass

        def _build_confirm_panel(self):
            panel = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
            panel.set_name('confirm-panel')
            panel.set_margin_top(6); panel.set_margin_bottom(8); panel.set_margin_start(12); panel.set_margin_end(12)
            self.confirm_img = Gtk.Image()
            panel.pack_start(self.confirm_img, False, False, 4)
            text = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
            text.set_valign(Gtk.Align.CENTER)
            self.confirm_title = Gtk.Label(xalign=0)
            self.confirm_title.set_name('confirm-title')
            self.confirm_sub = Gtk.Label(xalign=0)
            self.confirm_sub.set_name('confirm-sub')
            text.pack_start(self.confirm_title, False, False, 0)
            text.pack_start(self.confirm_sub, False, False, 0)
            panel.pack_start(text, True, True, 0)
            self.confirm_yes = Gtk.Button()
            self.confirm_yes.set_valign(Gtk.Align.CENTER)
            self.confirm_yes.connect('clicked', self.on_confirm)
            self.confirm_no = Gtk.Button(label='Cancel')
            self.confirm_no.set_valign(Gtk.Align.CENTER)
            self.confirm_no.connect('clicked', lambda *_: self.hide_confirm())
            panel.pack_end(self.confirm_yes, False, False, 0)
            panel.pack_end(self.confirm_no, False, False, 0)
            return panel

        def show_confirm(self, label, icon, cmd):
            title, sub = POWER_CONFIRM[icon]
            self._confirm_cmd = cmd
            self.confirm_title.set_text(title)
            self.confirm_sub.set_text(sub)
            self.confirm_yes.set_label(label)
            style = self.confirm_yes.get_style_context()
            if icon == 'sleep':
                style.remove_class('destructive-action')
            else:
                style.add_class('destructive-action')
            fg = _fg_hex(self)
            self.confirm_img.set_from_pixbuf(_power_icon(icon, 22, fg) or icon_pixbuf(icon, 22, fg))
            self.confirm_yes.set_sensitive(False)
            if self._confirm_timer is not None:
                GLib.source_remove(self._confirm_timer)
            self._confirm_timer = GLib.timeout_add(CONFIRM_ARM_MS, self._arm_confirm)
            self.bottom_stack.set_visible_child_name('confirm')
            self.confirm_no.grab_focus()    # Enter cancels; the action needs a deliberate choice

        def _arm_confirm(self):
            self._confirm_timer = None
            self.confirm_yes.set_sensitive(True)
            return False

        def hide_confirm(self):
            if self._confirm_timer is not None:
                GLib.source_remove(self._confirm_timer)
                self._confirm_timer = None
            if self._confirm_cmd is None:
                return
            self._confirm_cmd = None
            self.bottom_stack.set_visible_child_name('power')
            self.search.grab_focus()

        def on_confirm(self, _btn):
            cmd = self._confirm_cmd
            if cmd:
                self.run_power(cmd)

        def on_power(self, _btn, label, icon, cmd):
            if icon in POWER_CONFIRM:
                self.show_confirm(label, icon, cmd)
            else:
                self.run_power(cmd)

        def run_power(self, cmd):
            self.close_menu()
            try:
                subprocess.Popen(cmd)
            except Exception:
                pass

        def on_key(self, _w, event):
            if event.keyval == Gdk.KEY_Escape:
                if self._confirm_cmd is not None:
                    self.hide_confirm()     # first Escape only leaves the question
                else:
                    self.close_menu()
                return True
            return False

        def position_window(self):
            display = Gdk.Display.get_default()
            seat = display.get_default_seat()
            pointer = seat.get_pointer()
            screen, x, y = pointer.get_position()
            monitor = display.get_monitor_at_point(x, y)
            # The work area is the monitor minus the panels, whatever their size or side.
            wa = monitor.get_workarea()
            px, py, w, h = fit_menu_geometry(wa.x, wa.y, wa.width, wa.height)
            self.set_default_size(w, h)
            self.move(px, py)


def _is_start_menu_pid(pid):
    try:
        cmdline = Path(f'/proc/{pid}/cmdline').read_bytes().decode('utf-8', 'ignore')
        return 'easylinux-start-menu' in cmdline
    except Exception:
        return False


def _toggle_existing():
    if not PID_FILE.exists():
        return False
    try:
        pid = int(PID_FILE.read_text().strip())
    except Exception:
        return False
    if pid != os.getpid() and _is_start_menu_pid(pid):
        try:
            os.kill(pid, signal.SIGTERM)
        except ProcessLookupError:
            return False
        except Exception:
            pass
        try:
            PID_FILE.unlink()
        except OSError:
            pass
        return True
    return False


def main():
    if not HAS_GTK:
        raise SystemExit('GTK3 (python3-gi) is required to run easylinux-start-menu')
    if _toggle_existing():
        return
    try:
        PID_FILE.write_text(str(os.getpid()))
    except OSError:
        pass
    win = StartMenu()
    for sig in (signal.SIGTERM, signal.SIGINT):
        try:
            GLib.unix_signal_add(GLib.PRIORITY_HIGH, sig, lambda: (win.close_menu(), False)[1])
        except Exception:
            pass
    try:
        win.position_window()
        win.show_all()
        win.populate()
        Gtk.main()
    finally:
        try:
            if PID_FILE.exists() and PID_FILE.read_text().strip() == str(os.getpid()):
                PID_FILE.unlink()
        except OSError:
            pass


if __name__ == '__main__':
    main()
