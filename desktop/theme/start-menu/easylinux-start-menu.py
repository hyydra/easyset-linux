#!/usr/bin/env python3
"""Minimal Windows-11-like Start menu for XFCE/easyset (portable, no app descriptions)."""
import json, os, signal, subprocess, sys
from pathlib import Path
import gi
gi.require_version('Gtk', '3.0')
from gi.repository import Gtk, Gdk, Gio, GLib, Pango, GdkPixbuf

PID_FILE = Path(os.environ.get('XDG_RUNTIME_DIR') or '/tmp') / 'easylinux-start-menu.pid'

APP_DIRS = [
    Path(os.environ.get('XDG_DATA_HOME', Path.home() / '.local/share')) / 'applications',
    Path('/usr/local/share/applications'),
    Path('/usr/share/applications'),
]
CONF = Path(os.environ.get('XDG_CONFIG_HOME', Path.home() / '.config')) / 'easylinux/start-menu.json'
DEFAULT_PINNED = [
    'xfce4-web-browser.desktop', 'xfce4-mail-reader.desktop', 'xfce4-file-manager.desktop',
    'xfce4-terminal-emulator.desktop', 'xfce-settings-manager.desktop',
]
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
    if not svg:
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

def load_conf():
    if CONF.exists():
        try:
            c = json.loads(CONF.read_text())
            c.setdefault('pinned', DEFAULT_PINNED)
            c.setdefault('recent', [])
            return c
        except Exception:
            pass
    return {'pinned': DEFAULT_PINNED, 'recent': []}

def save_conf(conf):
    CONF.parent.mkdir(parents=True, exist_ok=True)
    CONF.write_text(json.dumps(conf, ensure_ascii=False, indent=2))

def whisker_recent():
    # Find the whiskermenu plugin id dynamically (portable across XFCE panel layouts).
    try:
        r = subprocess.run(['xfconf-query', '-c', 'xfce4-panel', '-lv'], capture_output=True, text=True)
        if r.returncode != 0:
            return []
        plugin_id = None
        for line in r.stdout.splitlines():
            # lines like: /plugins/plugin-1  whiskermenu
            line = line.strip()
            if line.endswith('whiskermenu') and '/plugins/plugin-' in line:
                plugin_id = line.split()[0].rsplit('-', 1)[-1]
                break
        if not plugin_id:
            return []
        r = subprocess.run(['xfconf-query', '-c', 'xfce4-panel', '-p', f'/plugins/plugin-{plugin_id}/recent'],
                           capture_output=True, text=True)
        if r.returncode != 0:
            return []
        out = r.stdout.strip()
        items = []
        for part in out.replace('[', '\n').replace(']', '\n').replace(',', '\n').splitlines():
            part = part.strip().strip('"').strip("'")
            # normalize odd names like foo.desktop.desktop
            if part.endswith('.desktop.desktop'):
                part = part[:-8]
            if part.endswith('.desktop'):
                items.append(part)
        return items
    except Exception:
        return []

def iter_desktops():
    seen = set()
    for d in APP_DIRS:
        if not d.is_dir(): continue
        for p in sorted(d.glob('*.desktop')):
            if p.name in seen: continue
            seen.add(p.name)
            yield p

def _has_key(k, group, key):
    try:
        keys = k.get_keys(group)
        # PyGObject returns (keys_list, n_keys)
        if isinstance(keys, tuple):
            keys = keys[0]
        return key in keys
    except Exception:
        return False

def load_apps():
    apps = {}
    for p in iter_desktops():
        try:
            k = GLib.KeyFile()
            k.load_from_file(str(p), GLib.KeyFileFlags.NONE)
            try:
                if _has_key(k, 'Desktop Entry', 'Type') and k.get_string('Desktop Entry', 'Type') not in ('Application',):
                    continue
            except Exception:
                pass
            try:
                if k.get_boolean('Desktop Entry', 'NoDisplay'):
                    continue
            except Exception:
                pass
            try:
                if k.get_boolean('Desktop Entry', 'Hidden'):
                    continue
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
            if not exec_key:
                continue
            apps[p.name] = {'id': p.name, 'name': name, 'icon': icon, 'path': str(p), 'cats': cats}
        except Exception:
            continue
    return apps

def _fg_hex(widget):
    try:
        ctx = widget.get_style_context()
        ok, col = ctx.lookup_color('theme_fg_color')
        if ok:
            r,g,b = int(col.red*255), int(col.green*255), int(col.blue*255)
            return '#%02x%02x%02x' % (r,g,b)
    except Exception:
        pass
    return '#e5e7eb'

def icon_pixbuf(name, size, fg_hex=None):
    theme = Gtk.IconTheme.get_default()
    if not name: name = 'application-x-executable'
    if os.path.isabs(name) and os.path.exists(name):
        try: return GdkPixbuf.Pixbuf.new_from_file_at_scale(name, size, size, True)
        except Exception: pass
    try:
        info = theme.lookup_icon(name, size, Gtk.IconLookupFlags.FORCE_SIZE)
        if info:
            fn = info.get_filename() or ''
            # easyset monochrome icons are dark grey; recolor to theme fg for dark/light contrast
            if fg_hex and fn.endswith('.svg') and '/easylinux/' in fn:
                try:
                    svg = Path(fn).read_text()
                    import re
                    svg2 = re.sub(r'stroke="[^"]+"', f'stroke="{fg_hex}"', svg)
                    svg2 = re.sub(r'fill="(?!none)[^"]+"', f'fill="{fg_hex}"', svg2)
                    if svg2 != svg:
                        loader = GdkPixbuf.PixbufLoader.new_with_type('svg')
                        loader.set_size(size, size)
                        loader.write(svg2.encode())
                        loader.close()
                        pb = loader.get_pixbuf()
                        if pb: return pb
                except Exception:
                    pass
            # for symbolic icons, render with theme fg color for contrast
            if fg_hex and str(name).endswith('-symbolic'):
                try:
                    m = __import__('re').match(r'#?([0-9a-fA-F]{6})', fg_hex)
                    if m:
                        h = m.group(1)
                        fg = Gdk.RGBA(int(h[0:2],16)/255, int(h[2:4],16)/255, int(h[4:6],16)/255, 1)
                        res = info.load_symbolic(fg, None, None, None)
                        pb = res[0] if isinstance(res, tuple) else res
                        if pb: return pb
                except Exception:
                    pass
            return info.load_icon()
    except Exception:
        pass
    try: return theme.load_icon('application-x-executable', size, Gtk.IconLookupFlags.FORCE_SIZE)
    except Exception: return None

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
        self.apps = load_apps()
        self.conf = load_conf()
        self.filtered = None
        self.show_all_apps = False

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        root.set_name('start-root')
        self.add(root)

        # search
        top = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        top.set_name('top-block')
        top.set_margin_top(18); top.set_margin_bottom(8); top.set_margin_start(18); top.set_margin_end(18)
        self.search = Gtk.SearchEntry()
        self.search.set_placeholder_text('Search apps, settings, documents')
        self.search.connect('search-changed', self.on_search)
        top.pack_start(self.search, False, False, 0)
        root.pack_start(top, False, False, 0)

        # Pinned section
        hdr = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
        hdr.set_margin_start(22); hdr.set_margin_end(22); hdr.set_margin_top(6); hdr.set_margin_bottom(6)
        self.section_label = Gtk.Label(label='Pinned')
        self.section_label.set_xalign(0)
        self.section_label.set_name('section-label')
        hdr.pack_start(self.section_label, True, True, 0)
        self.toggle_btn = Gtk.Button(label='All apps >')
        self.toggle_btn.set_relief(Gtk.ReliefStyle.NONE)
        self.toggle_btn.connect('clicked', self.on_toggle)
        hdr.pack_end(self.toggle_btn, False, False, 0)
        root.pack_start(hdr, False, False, 0)

        # app area (pinned / all / search results)
        sc = Gtk.ScrolledWindow()
        sc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sc.get_style_context().add_class('app-area')
        sc.set_min_content_height(220)
        self.flow = Gtk.FlowBox()
        self.flow.set_valign(Gtk.Align.START)
        self.flow.set_max_children_per_line(6)
        self.flow.set_min_children_per_line(4)
        self.flow.set_selection_mode(Gtk.SelectionMode.NONE)
        self.flow.set_homogeneous(True)
        self.flow.set_column_spacing(6)
        self.flow.set_row_spacing(6)
        self.flow.set_margin_start(18); self.flow.set_margin_end(18); self.flow.set_margin_bottom(6)
        sc.add(self.flow)
        root.pack_start(sc, True, True, 0)

        # Recommended / recent section
        self.rec_hdr = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
        self.rec_hdr.set_margin_start(22); self.rec_hdr.set_margin_end(22); self.rec_hdr.set_margin_top(4); self.rec_hdr.set_margin_bottom(6)
        rec_label = Gtk.Label(label='Recommended')
        rec_label.set_xalign(0)
        rec_label.set_name('section-label')
        self.rec_hdr.pack_start(rec_label, True, True, 0)
        root.pack_start(self.rec_hdr, False, False, 0)

        rec_sc = Gtk.ScrolledWindow()
        rec_sc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.NEVER)
        rec_sc.get_style_context().add_class('app-area')
        rec_sc.set_min_content_height(110)
        self.rec_flow = Gtk.FlowBox()
        self.rec_flow.set_valign(Gtk.Align.START)
        self.rec_flow.set_max_children_per_line(6)
        self.rec_flow.set_min_children_per_line(4)
        self.rec_flow.set_selection_mode(Gtk.SelectionMode.NONE)
        self.rec_flow.set_homogeneous(True)
        self.rec_flow.set_column_spacing(6)
        self.rec_flow.set_row_spacing(6)
        self.rec_flow.set_margin_start(18); self.rec_flow.set_margin_end(18); self.rec_flow.set_margin_bottom(8)
        rec_sc.add(self.rec_flow)
        self.rec_sc = rec_sc
        root.pack_start(rec_sc, False, False, 0)

        # bottom power bar
        sep = Gtk.Separator(orientation=Gtk.Orientation.HORIZONTAL)
        root.pack_start(sep, False, False, 0)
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
            b.connect('clicked', self.on_power, cmd)
            bottom.pack_end(b, False, False, 0)
        root.pack_start(bottom, False, False, 0)

        self.apply_css()
        self.populate()
        self.connect('map-event', self.on_map)
        self.connect('button-press-event', self.on_button_press)
        self.connect('grab-broken-event', self.on_grab_broken)
        self.connect('key-press-event', self.on_key)
        self.connect('focus-out-event', self.on_focus_out)
        self.connect('notify::is-active', self.on_active_changed)
        self.connect('destroy', lambda *a: self.close_menu())

    def apply_css(self):
        css = b"""
        #start-root { background: @theme_bg_color; color: @theme_fg_color; border-radius: 12px; border: 1px solid alpha(@borders,0.8); }
        #start-root flowbox, #start-root flowboxchild, #start-root scrolledwindow, #start-root viewport { background: transparent; background-color: transparent; }
        #top-block entry { min-height: 36px; border-radius: 8px; }
        #section-label { font-weight: bold; font-size: 13px; }
        #power-bar { padding-top: 2px; background: transparent; }
        #user-label { opacity: 0.9; }
        .app-tile { padding: 10px 6px; border-radius: 8px; min-width: 96px; min-height: 84px; background: transparent; box-shadow: none; border: none; }
        .app-tile:hover { background: alpha(@theme_selected_bg_color,0.15); }
        .app-name { font-size: 11px; }
        .rec-tile { padding: 6px 8px; border-radius: 8px; background: transparent; box-shadow: none; border: none; }
        .rec-tile:hover { background: alpha(@theme_selected_bg_color,0.15); }
        #power-bar button { background: transparent; box-shadow: none; border: none; }
        #power-bar button:hover { background: alpha(@theme_selected_bg_color,0.15); border-radius: 8px; }
        #power-bar button image { color: @theme_fg_color; -gtk-icon-style: symbolic; }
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
        lbl = Gtk.Label(label=app.get('name',''))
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
        return btn

    def apps_for_view(self):
        q = (self.search.get_text() or '').strip().lower()
        if q:
            items = [a for a in self.apps.values() if q in a['name'].lower() or q in a['id'].lower()]
            return sorted(items, key=lambda a: a['name'].lower())
        if self.show_all_apps:
            return sorted(self.apps.values(), key=lambda a: a['name'].lower())
        # pinned
        items = []
        for id_ in self.conf.get('pinned', DEFAULT_PINNED):
            if id_ in self.apps: items.append(self.apps[id_])
        return items

    def recent_apps(self):
        items = []
        seen = set()
        for id_ in (self.conf.get('recent', []) + whisker_recent()):
            if id_ in seen: continue
            seen.add(id_)
            if id_ in self.apps:
                items.append(self.apps[id_])
            if len(items) >= 12: break
        return items

    def clear_rec(self):
        for ch in self.rec_flow.get_children():
            self.rec_flow.remove(ch)

    def make_recent_tile(self, app):
        # same compact grid tile as pinned, for a consistent Win11-like grid
        return self.make_tile(app)

    def populate(self):
        self.clear_flow()
        items = self.apps_for_view()
        for app in items:
            self.flow.add(self.make_tile(app))
        self.flow.show_all()
        q = self.search.get_text().strip()
        if q:
            self.section_label.set_text('Results')
            self.toggle_btn.hide()
            self.rec_hdr.hide(); self.rec_sc.hide()
        else:
            self.toggle_btn.show()
            if self.show_all_apps:
                self.section_label.set_text('All apps')
                self.toggle_btn.set_label('< Pinned')
                self.rec_hdr.hide(); self.rec_sc.hide()
            else:
                self.section_label.set_text('Pinned')
                self.toggle_btn.set_label('All apps >')
                self.clear_rec()
                rec = self.recent_apps()
                for app in rec:
                    self.rec_flow.add(self.make_recent_tile(app))
                self.rec_flow.show_all()
                (self.rec_hdr.show_all(), self.rec_sc.show_all()) if rec else (self.rec_hdr.hide(), self.rec_sc.hide())

    def on_search(self, *_):
        self.populate()

    def on_toggle(self, *_):
        self.show_all_apps = not self.show_all_apps
        self.populate()

    def close_menu(self):
        if self._closing:
            return
        self._closing = True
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
        if self._closing:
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
        wx, wy = self.get_position()
        ww, wh = self.get_size()
        if not (wx <= event.x_root < wx + ww and wy <= event.y_root < wy + wh):
            self.close_menu()
            return True
        return False

    def on_grab_broken(self, _widget, event):
        # Only dismiss if another application stole the grab (not an internal popup).
        if getattr(event, 'grab_window', None) is None:
            self.close_menu()
        return False

    def on_focus_out(self, _widget, _event):
        self.close_menu()
        return False

    def on_active_changed(self, *_args):
        if self.is_active():
            self._was_active = True
        elif self._was_active:
            self.close_menu()

    def launch(self, app):
        # remember recent
        rec = [app['id']] + [x for x in self.conf.get('recent', []) if x != app['id']]
        self.conf['recent'] = rec[:10]
        try: save_conf(self.conf)
        except Exception: pass
        self.close_menu()
        try:
            Gio.DesktopAppInfo.new(app['id']).launch([], None)
        except Exception:
            try: subprocess.Popen(['gtk-launch', app['id']])
            except Exception: pass

    def on_power(self, _btn, cmd):
        self.close_menu()
        try: subprocess.Popen(cmd)
        except Exception: pass

    def on_key(self, _w, event):
        if event.keyval == Gdk.KEY_Escape:
            self.close_menu(); return True
        return False

    def position_window(self):
        display = Gdk.Display.get_default()
        seat = display.get_default_seat()
        pointer = seat.get_pointer()
        screen, x, y = pointer.get_position()
        monitor = display.get_monitor_at_point(x, y)
        geo = monitor.get_geometry()

        # Panel height — use xfconf (xfce4-panel default is 56)
        try:
            import subprocess
            pf = subprocess.run(
                ['xfconf-query', '-c', 'xfce4-panel', '-p', '/panels/0/panel-size',
                 '-n', '-t', 'int', '--'],
                capture_output=True, text=True, timeout=3
            )
            panel_h = int(pf.stdout.strip()) if pf.returncode == 0 else 56
        except Exception:
            panel_h = 56
        panel_h += 8   # small gap

        w, h = 700, 620
        # Clamp Y so the bottom edge never goes into the panel zone
        max_py = geo.y + geo.height - panel_h - h
        px = geo.x + 16
        py = max_py
        if py < geo.y + 10:
            py = geo.y + 10
        # Also clamp X so it stays on-screen
        if px + w > geo.x + geo.width:
            px = geo.x + geo.width - w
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
        Gtk.main()
    finally:
        try:
            if PID_FILE.exists() and PID_FILE.read_text().strip() == str(os.getpid()):
                PID_FILE.unlink()
        except OSError:
            pass

if __name__ == '__main__':
    main()
