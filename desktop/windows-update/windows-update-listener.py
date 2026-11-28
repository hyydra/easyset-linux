#!/usr/bin/env python3
"""Offers updates after the computer wakes up or the lid is opened.

It only looks at the package lists the system already has (no root, no download) and,
at most once a day, opens a window that asks. It never installs or restarts anything.
"""
import os
import subprocess
import sys

sys.dont_write_bytecode = True
import windows_update_core as core

import dbus
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

GUI_SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "windows-update-gui.py")
DELAY = 15   # seconds; also merges the wake and lid events into one check
pending = False


def offer_updates():
    global pending
    pending = False
    try:
        if core.should_prompt():
            core.log("[Listener] Updates are available; asking the user.")
            env = dict(os.environ)
            env.setdefault("DISPLAY", ":0")
            subprocess.Popen([GUI_SCRIPT, "--automatic"], env=env)
            core.mark_prompted()
    except OSError as e:
        core.log(f"[Listener] Could not offer updates: {e}")
    return False


def schedule():
    global pending
    if not pending:
        pending = True
        GLib.timeout_add_seconds(DELAY, offer_updates)


def on_prepare_for_sleep(sleeping):
    if not sleeping:
        schedule()


def on_upower_changed(_interface, changed, _invalidated):
    if "LidIsClosed" in changed and not changed["LidIsClosed"]:
        schedule()


def main():
    try:
        core.check_boot()
    except OSError as e:
        core.log(f"[Listener] Boot check failed: {e}")

    DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    bus.add_signal_receiver(on_prepare_for_sleep, signal_name="PrepareForSleep",
                            dbus_interface="org.freedesktop.login1.Manager",
                            bus_name="org.freedesktop.login1")
    bus.add_signal_receiver(on_upower_changed, signal_name="PropertiesChanged",
                            dbus_interface="org.freedesktop.DBus.Properties",
                            bus_name="org.freedesktop.UPower", path="/org/freedesktop/UPower")
    core.log("[Listener] Waiting for wake-up and lid-open events.")
    GLib.MainLoop().run()


if __name__ == "__main__":
    main()
