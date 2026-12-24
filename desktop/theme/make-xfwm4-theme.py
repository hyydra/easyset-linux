#!/usr/bin/env python3
"""Build easylinux window-frame themes for xfwm4 from the installed Yaru frames.

The frame itself (borders, title bar, corners) is copied from Yaru; only the title bar buttons are
replaced by the easylinux line glyphs, so windows match the icon set. Each button is drawn over the
frame's own title bar color, with a soft hover/pressed background (close turns red).

usage: make-xfwm4-theme.py THEMES_DIR [SOURCE_THEMES_DIR]
Writes THEMES_DIR/easylinux<suffix>/xfwm4 for every SOURCE_THEMES_DIR/Yaru<suffix>/xfwm4
(Yaru, Yaru-dark, Yaru-hdpi, ...).
"""
import importlib.util
import os
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("make_icons", os.path.join(HERE, "make-icons.py"))
mi = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mi)

import gi
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf

BUTTONS = {  # xfwm4 button -> glyph
    "close": "wm-close", "hide": "wm-min", "maximize": "wm-max", "maximize-toggled": "wm-unmax",
    "shade": "wm-shade", "shade-toggled": "wm-unshade", "stick": "wm-stick", "stick-toggled": "wm-stick",
    "menu": "menu",
}


def title_color(frame, state):
    pb = GdkPixbuf.Pixbuf.new_from_file(os.path.join(frame, "title-3-%s.png" % state))
    px = pb.get_pixels()
    y = pb.get_height() // 2
    i = y * pb.get_rowstride()
    return "#%02x%02x%02x" % (px[i], px[i + 1], px[i + 2])


def button_svg(size, bg, glyph_body, ink, hover=None, hover_opacity=0.0):
    scale = size / 36.0
    parts = ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 36 36">' % (size, size),
             '<rect width="36" height="36" fill="%s"/>' % bg]
    if hover:
        parts.append('<rect x="3" y="3" width="30" height="30" rx="7" fill="%s" fill-opacity="%s"/>' % (hover, hover_opacity))
    parts.append('<g transform="translate(9 9) scale(.75)" fill="none" stroke="%s" stroke-width="1.7" '
                 'stroke-linecap="round" stroke-linejoin="round">%s</g></svg>' % (ink, glyph_body))
    return "".join(parts)


def render(svg_text, path, size):
    loader = GdkPixbuf.PixbufLoader.new_with_type("svg")
    loader.set_size(size, size)
    loader.write(svg_text.encode())
    loader.close()
    loader.get_pixbuf().savev(path, "png", [], [])


def build(src, dst, dark):
    if os.path.isdir(dst):
        shutil.rmtree(dst)
    shutil.copytree(src, dst)
    probe = GdkPixbuf.Pixbuf.new_from_file(os.path.join(dst, "close-active.png"))
    size = probe.get_width()
    ink = {"active": "#e4e4e4" if dark else "#2e3436", "inactive": "#7d7d7d" if dark else "#9a9a9a"}
    hover = "#ffffff" if dark else "#000000"
    glyphs = mi.GLYPHS
    for button, g in BUTTONS.items():
        body = glyphs[g][0]
        for state in ("active", "inactive", "prelight", "pressed"):
            base = "active" if state in ("prelight", "pressed") else state
            bg = title_color(dst, base)
            if state in ("active", "inactive"):
                svg = button_svg(size, bg, body, ink[state])
            elif button == "close":
                svg = button_svg(size, bg, body, "#ffffff", "#e5484d" if state == "prelight" else "#c13a3f", 1)
            else:
                svg = button_svg(size, bg, body, ink["active"], hover, 0.14 if state == "prelight" else 0.26)
            render(svg, os.path.join(dst, "%s-%s.png" % (button, state)), size)


def main(themes, src_root="/usr/share/themes"):
    built = []
    for name in sorted(os.listdir(src_root)):
        if not (name == "Yaru" or name.startswith("Yaru-")):
            continue
        # only the plain grey frames: Yaru, Yaru-dark and their -hdpi/-xhdpi variants
        rest = name[len("Yaru"):]
        if rest.split("-hdpi")[0].split("-xhdpi")[0] not in ("", "-dark"):
            continue
        src = os.path.join(src_root, name, "xfwm4")
        if not os.path.isdir(src):
            continue
        out = os.path.join(themes, "easylinux" + rest, "xfwm4")
        build(src, out, dark="-dark" in rest)
        built.append("easylinux" + rest)
    print("built frame themes: %s" % " ".join(built))


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main(sys.argv[1], *(sys.argv[2:3]))
