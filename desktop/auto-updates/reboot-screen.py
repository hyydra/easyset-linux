#!/usr/bin/env python3
"""Full-screen "restarting for updates" screen, Windows style, shown before an automatic reboot.

Exit status: 0 = go ahead and reboot, 10 = the user chose Postpone.
usage: reboot-screen.py [SECONDS]
"""
import sys

import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk  # noqa: E402

POSTPONED = 10
CSS = b"""
window { background-color: #0067c0; }
label { color: #ffffff; }
.title { font-size: 26px; font-weight: 300; }
.line  { font-size: 16px; }
spinner { color: #ffffff; min-width: 56px; min-height: 56px; }
button { background: transparent; color: #ffffff; border: 1px solid #ffffff; border-radius: 4px;
         box-shadow: none; text-shadow: none; padding: 6px 28px; }
button:hover { background: rgba(255,255,255,.18); }
"""


def countdown_text(seconds):
    return "Your computer will restart in %d second%s." % (seconds, "" if seconds == 1 else "s")


def main(seconds):
    provider = Gtk.CssProvider()
    provider.load_from_data(CSS)
    Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), provider,
                                             Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
    result = {"code": POSTPONED}
    left = [seconds]

    win = Gtk.Window(title="Restarting for updates")
    win.set_keep_above(True)
    win.fullscreen()
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=18)
    box.set_halign(Gtk.Align.CENTER)
    box.set_valign(Gtk.Align.CENTER)
    spinner = Gtk.Spinner()
    spinner.start()
    box.pack_start(spinner, False, False, 0)

    def label(text, cls):
        w = Gtk.Label(label=text)
        w.get_style_context().add_class(cls)
        box.pack_start(w, False, False, 0)
        return w

    title = label("Updates need a restart", "title")
    count = label(countdown_text(seconds), "line")
    note = label("Save your work. Don't turn off your computer.", "line")
    later = Gtk.Button(label="Postpone")
    later.set_halign(Gtk.Align.CENTER)
    later.connect("clicked", lambda *_: Gtk.main_quit())
    box.pack_start(later, False, False, 12)
    win.add(box)
    win.connect("delete-event", lambda *_: Gtk.main_quit())   # closing the window postpones

    def finish():
        result["code"] = 0
        Gtk.main_quit()
        return False

    def tick():
        left[0] -= 1
        if left[0] > 0:
            count.set_text(countdown_text(left[0]))
            return True
        title.set_text("Restarting")
        count.set_text("Finishing your updates.")
        note.set_text("Don't turn off your computer.")
        later.hide()
        GLib.timeout_add_seconds(3, finish)
        return False

    GLib.timeout_add_seconds(1, tick)
    win.show_all()
    Gtk.main()
    return result["code"]


if __name__ == "__main__":
    sys.exit(main(int(sys.argv[1]) if len(sys.argv) > 1 else 60))
