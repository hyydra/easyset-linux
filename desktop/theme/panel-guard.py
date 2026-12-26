#!/usr/bin/env python3
"""Nothing leaves the taskbar by accident: a panel item taken off with XFCE's own "Remove" is put back.

XFCE can only lock a whole panel, and that would also block pinning. So this small user service
remembers the panel's items and their settings, and restores an item that disappears. Allowed to go:
  - what easyset takes off itself (Unpin from taskbar, panel-look.sh, ...): those touch ALLOW first
  - items whose plugin is no longer installed
  - most of the items at once: that is another layout being loaded, not a removal
Adding, moving and changing items is not affected. To take something off by hand:
  systemctl --user stop easylinux-panel-guard
"""
import os
import re
import shutil
import sys
import time
from pathlib import Path

CHANNEL = 'xfce4-panel'
SETTLE_MS = 1500        # the panel saves a removal in several steps: wait until it is quiet
ALLOW_SECONDS = 10
MAX_RESTORES = 5        # per minute; more means that something else keeps taking the item off
PANEL_DIR = Path(os.environ.get('XDG_CONFIG_HOME') or Path.home() / '.config') / 'xfce4/panel'
ALLOW = Path(os.environ.get('XDG_RUNTIME_DIR') or '/nonexistent') / 'easyset-panel-change'
PLUGIN_DIRS = [Path(d) / 'xfce4/panel/plugins'
               for d in (os.environ.get('XDG_DATA_DIRS') or '/usr/local/share:/usr/share').split(':') if d]


def layout(props):
    """{panel path: [plugin ids]} of the panels in use. A deleted panel can leave its list behind, with
    items that no longer exist or that are now on another panel, so only the ones in /panels count."""
    used = props.get('/panels')
    used = used.unpack() if used is not None else None
    out = {}
    for path, value in props.items():
        m = re.fullmatch(r'(/panels/panel-(\d+))/plugin-ids', path)
        if m and (not isinstance(used, list) or int(m.group(2)) in used):
            out[m.group(1)] = list(value.unpack())
    return out


def plugin_type(props, plugin_id):
    value = props.get('/plugins/plugin-%d' % plugin_id)
    return value.unpack() if value is not None else None


def is_complete(props):
    """False while the panel is halfway through a change (an item without its settings)."""
    panels = layout(props)
    return bool(panels) and all(plugin_type(props, i) for ids in panels.values() for i in ids)


def missing_items(old, new):
    """{panel: [ids]} that were on a panel and are now on none. Panels that are gone are left out."""
    left = {i for ids in new.values() for i in ids}
    out = {p: [i for i in ids if i not in left] for p, ids in old.items() if p in new}
    return {p: ids for p, ids in out.items() if ids}


def merge(old, new, back):
    """new with the ids in back put after the neighbour that they had in old."""
    out = list(new)
    for pos, i in enumerate(old):
        if i in back and i not in out:
            before = next((x for x in reversed(old[:pos]) if x in out), None)
            out.insert(out.index(before) + 1 if before is not None else 0, i)
    return out


def read_files():
    """{plugin id: {relative path: symlink target or bytes}}: launcher-N/ and <type>-N.rc."""
    out = {}
    for entry in PANEL_DIR.glob('*'):
        m = re.fullmatch(r'.+-(\d+)(\.rc)?', entry.name)
        if not m:
            continue
        files = out.setdefault(int(m.group(1)), {})
        for f in (entry.iterdir() if entry.is_dir() else [entry]):
            if f.is_symlink():
                files[f.relative_to(PANEL_DIR)] = os.readlink(f)
            elif f.is_file():
                files[f.relative_to(PANEL_DIR)] = f.read_bytes()
    return out


def write_files(files):
    for rel, content in files.items():
        path = PANEL_DIR / rel
        if path.exists() or path.is_symlink():
            continue
        path.parent.mkdir(parents=True, exist_ok=True)
        if isinstance(content, str):
            path.symlink_to(content)
        else:
            path.write_bytes(content)


def installed(name):
    return any((d / (name + '.desktop')).exists() for d in PLUGIN_DIRS)


class Guard:
    def __init__(self):
        from gi.repository import Gio, GLib
        self.Gio, self.GLib = Gio, GLib
        self.bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        self.timer = 0
        self.props = self.files = None
        self.restores = []
        for signal in ('PropertyChanged', 'PropertyRemoved'):
            self.bus.signal_subscribe(None, 'org.xfce.Xfconf', signal, '/org/xfce/Xfconf', CHANNEL,
                                      Gio.DBusSignalFlags.NONE, self.changed)
        self.check()

    def call(self, name, path, method, args):
        return self.bus.call_sync(name, path, name, method, args, None, self.Gio.DBusCallFlags.NONE, 5000, None)

    def xfconf(self, method, signature, *args):
        return self.call('org.xfce.Xfconf', '/org/xfce/Xfconf', method, self.GLib.Variant(signature, args))

    def read_props(self):
        table = self.xfconf('GetAllProperties', '(ss)', CHANNEL, '/').get_child_value(0)
        out = {}
        for n in range(table.n_children()):
            entry = table.get_child_value(n)
            out[entry.get_child_value(0).get_string()] = entry.get_child_value(1).get_variant()
        return out

    def changed(self, *_args):
        if self.timer:
            self.GLib.source_remove(self.timer)
        self.timer = self.GLib.timeout_add(SETTLE_MS, self.settled)

    def settled(self):
        self.timer = 0
        self.check()
        return False

    def check(self):
        try:
            props = self.read_props()
            if self.props is not None:
                gone = self.to_restore(props)
                if gone:
                    self.restore(props, gone)
                    return          # the restored settings raise new signals, which end up here again
            if is_complete(props):
                self.props, self.files = props, read_files()
        except (self.GLib.Error, OSError) as e:
            print('panel guard: %s' % e, file=sys.stderr, flush=True)

    def to_restore(self, props):
        old, new = layout(self.props), layout(props)
        gone = missing_items(old, new)
        gone = {p: [i for i in ids if installed(plugin_type(self.props, i))] for p, ids in gone.items()}
        gone = {p: ids for p, ids in gone.items() if ids}
        if not gone:
            return {}
        try:
            if time.time() - ALLOW.stat().st_mtime < ALLOW_SECONDS:
                return {}
        except OSError:
            pass
        if any(len(ids) * 2 > len(old[p]) for p, ids in gone.items()):
            return {}
        now = time.monotonic()
        self.restores = [t for t in self.restores if now - t < 60]
        if len(self.restores) >= MAX_RESTORES:
            print('panel guard: items keep disappearing, giving up on %s' % gone, file=sys.stderr, flush=True)
            return {}
        self.restores.append(now)
        return gone

    def restore(self, props, gone):
        Variant = self.GLib.Variant
        old, new = layout(self.props), layout(props)
        for panel, ids in gone.items():
            for i in ids:
                write_files(self.files.get(i, {}))
                base = '/plugins/plugin-%d' % i
                for path, value in self.props.items():
                    if path == base or path.startswith(base + '/'):
                        self.xfconf('SetProperty', '(ssv)', CHANNEL, path, value)
            merged = [Variant('i', i) for i in merge(old[panel], new[panel], ids)]
            self.xfconf('SetProperty', '(ssv)', CHANNEL, panel + '/plugin-ids', Variant('av', merged))
            print('panel guard: put back %s' % ', '.join(plugin_type(self.props, i) for i in ids), flush=True)
        # the panel reads its items only when it starts
        owned = self.call('org.freedesktop.DBus', '/org/freedesktop/DBus', 'NameHasOwner',
                          Variant('(s)', ('org.xfce.Panel',))).unpack()[0]
        if owned:
            self.call('org.xfce.Panel', '/org/xfce/Panel', 'Terminate', Variant('(b)', (True,)))


def main():
    if not shutil.which('xfconf-query'):
        return 0                    # not XFCE
    guard = Guard()
    guard.GLib.MainLoop().run()
    return 0


if __name__ == '__main__':
    sys.exit(main())
