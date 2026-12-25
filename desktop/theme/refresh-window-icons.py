#!/usr/bin/env python3
"""Give open windows the current icons: refresh-window-icons.py <icon theme name>

The taskbar shows the picture each window stored when it was opened (_NET_WM_ICON). Many programs
never update it, so after a light/dark switch or an icon rebuild they keep a dark or outdated icon
until they are restarted. Only windows whose icon is part of our own theme are touched. X11 only.
"""
import ctypes
import glob
import os
import re
import subprocess
import sys

SIZES = (16, 24, 32, 48, 64)


def desktop_icons(app_dirs):
    """{lower-case window class: icon name} from the installed .desktop files."""
    found = {}
    for folder in app_dirs:
        for path in sorted(glob.glob(os.path.join(folder, "*.desktop"))):
            try:
                with open(path, encoding="utf-8", errors="replace") as f:
                    entry = f.read().split("[Desktop Entry]", 1)[-1].split("\n[", 1)[0]
            except OSError:
                continue
            keys = dict(line.split("=", 1) for line in entry.splitlines() if "=" in line)
            icon = keys.get("Icon", "").strip()
            if not icon or "/" in icon:
                continue
            app = os.path.basename(path)[:-len(".desktop")]
            for name in (keys.get("StartupWMClass", "").strip(), app, app.rsplit(".", 1)[-1]):
                if name:
                    found.setdefault(name.lower(), icon)
    return found


def icon_file(theme_dir, classes, by_class):
    """The file in our theme for a window with these class names, or None."""
    for cls in classes:
        for name in (by_class.get(cls.lower()), cls, cls.lower()):
            for ext in (".svg", ".png"):
                path = os.path.join(theme_dir, "scalable", "%s%s" % (name, ext))
                if name and "/" not in name and os.path.exists(path):
                    return path
    return None


def xprop(*args):
    return subprocess.run(("xprop",) + args, capture_output=True, text=True, check=False).stdout


def icon_data(path):
    """_NET_WM_ICON contents: width, height and ARGB pixels for each size."""
    import gi
    gi.require_version("GdkPixbuf", "2.0")
    from gi.repository import GdkPixbuf
    values = []
    for size in SIZES:
        pix = GdkPixbuf.Pixbuf.new_from_file_at_size(path, size, size).add_alpha(False, 0, 0, 0)
        width, height, stride, raw = pix.get_width(), pix.get_height(), pix.get_rowstride(), pix.get_pixels()
        values += [width, height]
        for y in range(height):
            for x in range(width):
                r, g, b, a = raw[y * stride + x * 4:y * stride + x * 4 + 4]
                values.append(a << 24 | r << 16 | g << 8 | b)
    return values


def main(theme):
    data = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    theme_dir = os.path.join(data, "icons", theme)
    if not os.path.isdir(theme_dir) or not os.environ.get("DISPLAY"):
        return 0
    x11 = ctypes.CDLL("libX11.so.6")
    x11.XOpenDisplay.restype = ctypes.c_void_p
    x11.XInternAtom.restype = ctypes.c_ulong
    x11.XInternAtom.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]
    x11.XChangeProperty.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_ulong, ctypes.c_ulong,
                                    ctypes.c_int, ctypes.c_int, ctypes.c_void_p, ctypes.c_int]
    x11.XCloseDisplay.argtypes = x11.XSync.argtypes = None
    # a window may close while we work: ignore that error instead of exiting
    handler_type = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p)
    handler = handler_type(lambda _display, _event: 0)
    x11.XSetErrorHandler(handler)
    display = x11.XOpenDisplay(None)
    if not display:
        return 0
    atom = x11.XInternAtom(display, b"_NET_WM_ICON", 0)
    by_class = desktop_icons([os.path.join(data, "applications"), "/usr/local/share/applications",
                              "/usr/share/applications"])
    cardinal, replace, count = 6, 0, 0
    for xid in re.findall(r"0x[0-9a-f]+", xprop("-root", "_NET_CLIENT_LIST")):
        path = icon_file(theme_dir, re.findall(r'"([^"]*)"', xprop("-id", xid, "WM_CLASS")), by_class)
        if not path:
            continue
        values = icon_data(path)
        # format 32 means an array of C longs, also on 64-bit systems
        x11.XChangeProperty(display, int(xid, 16), atom, cardinal, 32, replace,
                            (ctypes.c_ulong * len(values))(*values), len(values))
        count += 1
    x11.XSync(ctypes.c_void_p(display), 0)
    x11.XCloseDisplay(ctypes.c_void_p(display))
    print("%d window icons refreshed" % count)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]) if len(sys.argv) == 2 else 2)
