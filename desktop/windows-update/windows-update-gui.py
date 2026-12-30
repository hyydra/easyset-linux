#!/usr/bin/env python3
"""easyset update manager window.

Asks before checking, before installing and before restarting. It never restarts the
computer by itself. The safe button always has the keyboard focus.
"""
import argparse
import fcntl
import os
import subprocess
import sys
import threading

sys.dont_write_bytecode = True
import windows_update_core as core

import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk

CSS_DATA = b"""
window { background: radial-gradient(circle at center, #005a9e 0%, #001f3f 100%); color: #ffffff; }
.title-text { font-size: 36px; font-weight: 600; color: #ffffff; }
.body-text { font-size: 16px; color: #e2e8f0; }
progressbar trough { background-color: rgba(255, 255, 255, 0.15); min-height: 8px; }
progressbar progress { background: #ffffff; min-height: 8px; }
button.btn-action { background: #ffffff; color: #005a9e; font-weight: bold; padding: 10px 24px; }
button.btn-action label { color: #005a9e; }
button.btn-action:focus { outline: 3px solid #7dd3fc; outline-offset: 2px; }
"""


class UpdateWindow(Gtk.Window):
    def __init__(self, fullscreen=False, automatic=False, then_sleep=False):
        super().__init__(title="Windows Update")
        self.set_icon_name("easylinux-update")
        self.set_default_size(720, 480)
        self.set_position(Gtk.WindowPosition.CENTER)
        self.then_sleep = then_sleep
        self.busy = False
        if automatic:
            self.set_focus_on_map(False)   # do not take keystrokes meant for another window
        if fullscreen:
            self.fullscreen()
        self.connect("delete-event", lambda *_: self.busy)   # cannot be closed mid-install
        self.connect("destroy", Gtk.main_quit)
        self.build()
        if automatic:
            self.work("Looking for updates...", core.plan, self.show_plan)
        else:
            self.show_page("Check for updates?",
                           "Your password is needed to refresh the list of updates. "
                           "Nothing is installed until you agree.",
                           ("Not now", self.close_window), ("Check for updates", self.start_check))

    def build(self):
        provider = Gtk.CssProvider()
        provider.load_from_data(CSS_DATA)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=20, margin=40)
        box.set_valign(Gtk.Align.CENTER)
        self.add(box)
        self.title_label = Gtk.Label()
        self.title_label.get_style_context().add_class("title-text")
        self.body_label = Gtk.Label(wrap=True, max_width_chars=64, justify=Gtk.Justification.CENTER)
        self.body_label.get_style_context().add_class("body-text")
        self.progress = Gtk.ProgressBar()
        self.buttons = Gtk.Box(spacing=16)
        self.buttons.set_halign(Gtk.Align.CENTER)
        for widget in (self.title_label, self.body_label, self.progress, self.buttons):
            box.pack_start(widget, False, False, 0)
        box.show_all()
        GLib.timeout_add(120, self.pulse)

    def pulse(self):
        if self.busy:
            self.progress.pulse()
        return True

    def show_page(self, title, body, *actions):
        """Show a message. The first action is the safe one and gets the focus."""
        self.title_label.set_text(title)
        self.body_label.set_text(body)
        self.progress.set_visible(self.busy)
        for child in self.buttons.get_children():
            child.destroy()
        for index, (label, callback) in enumerate(actions):
            button = Gtk.Button(label=label)
            button.get_style_context().add_class("btn-action")
            button.connect("clicked", lambda _b, cb=callback: cb())
            self.buttons.pack_start(button, False, False, 0)
            button.show()
            if index == 0:
                button.grab_focus()

    def work(self, title, func, done, body=""):
        """Run func in a thread, then done(result) in the GTK thread."""
        self.busy = True
        self.show_page(title, body)

        def finish(callback, value):
            self.busy = False
            callback(value)
            return False

        def target():
            try:
                result = func()
            except core.Cancelled as e:
                GLib.idle_add(finish, self.show_cancelled, str(e))
            except core.UpdateError as e:
                GLib.idle_add(finish, self.show_error, str(e))
            except Exception as e:   # never leave the window stuck as "busy"
                core.log(f"Unexpected error: {e!r}")
                GLib.idle_add(finish, self.show_error, f"Unexpected error: {e}")
            else:
                GLib.idle_add(finish, done, result)
        threading.Thread(target=target, daemon=True).start()

    def close_window(self):
        self.destroy()

    def start_check(self):
        def check():
            core.refresh()
            return core.plan()
        self.work("Checking for updates...", check, self.show_plan)

    def show_plan(self, packages):
        if not packages:
            if self.then_sleep:
                self.suspend()
            else:
                self.show_page("Up to date", "No package updates are available to install.",
                               ("Close", self.close_window))
            return
        count = len(packages)
        names = ", ".join(packages[:12]) + (f" and {count - 12} more" if count > 12 else "")
        self.show_page(f"Install {count} package update{'s' if count != 1 else ''}?",
                       f"{names}\n\nNo packages will be removed. Flatpak apps are updated too. "
                       "Your password is needed. You will be asked before any restart.",
                       ("Not now", self.close_window),
                       ("Install", lambda: self.start_install(count)))

    def start_install(self, count):
        self.work("Installing updates...", lambda: core.install(count), self.show_result,
                  "Keep the computer turned on. You can keep working.")

    def show_result(self, result):
        note = "" if result["flatpak_ok"] else (
            "\n\nFlatpak apps could not be updated. Details: " + core.LOG_FILE)
        if self.then_sleep and not note:
            self.suspend()
        elif result["restart"]:
            self.show_page("Restart needed", "The package updates are installed. Save your work "
                           "before you restart, or restart later." + note,
                           ("Later", self.close_window), ("Restart now", self.restart))
        else:
            self.show_page("Package updates installed", "No restart is needed." + note,
                           ("Close", self.close_window))

    def show_cancelled(self, message):
        self.show_page("No updates were installed", message, ("Close", self.close_window))

    def show_error(self, message):
        self.show_page("Something went wrong", f"{message}\n\nLog: {core.LOG_FILE}",
                       ("Close", self.close_window))

    def systemctl(self, verb):
        try:
            p = subprocess.run(["systemctl", verb], capture_output=True, text=True, check=False)
            error = p.stderr.strip() if p.returncode else None
        except OSError as e:
            error = str(e)
        if error is None:
            self.close_window()
        else:
            self.show_error(f"Could not {verb}: {error or 'unknown error'}")

    def restart(self):
        self.systemctl("reboot")

    def suspend(self):
        self.systemctl("suspend")


def main():
    parser = argparse.ArgumentParser(description="easyset update manager")
    parser.add_argument("--fullscreen", action="store_true")
    parser.add_argument("--windowed", action="store_true", help="default; kept for old launchers")
    parser.add_argument("--automatic", action="store_true", help="opened from the tray icon: show the updates that are already known")
    parser.add_argument("--then-sleep", action="store_true", help="suspend after a successful update")
    args = parser.parse_args()

    os.makedirs(core.DATA_DIR, exist_ok=True)
    lock = open(os.path.join(core.DATA_DIR, "windows-update.lock"), "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        if not args.automatic:
            core.notify("Windows Update", "The update window is already open.")
        return

    window = UpdateWindow(args.fullscreen and not args.windowed, args.automatic, args.then_sleep)
    window.show()
    Gtk.main()


if __name__ == "__main__":
    main()
