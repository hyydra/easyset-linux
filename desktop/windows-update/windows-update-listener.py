#!/usr/bin/env python3
"""
EasyLinux - Windows Update Event Listener for Linux Mint / Ubuntu
Listens for:
 1. System wake from sleep/suspend (logind PrepareForSleep: false)
 2. Laptop lid opened after being closed (UPower LidIsClosed: false)
"""

import sys
import os
import time
import subprocess
import dbus
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

HOME = os.path.expanduser("~")
GUI_SCRIPT = os.path.join(HOME, ".local/bin/windows-update-gui.py")
AGENT_SCRIPT = os.path.join(HOME, ".local/bin/windows-update-agent.sh")
LOG_FILE = os.path.join(HOME, ".local/share/windows-update.log")

last_trigger_time = 0
was_lid_closed = False

def log(msg):
    timestamp = time.strftime("%Y-%m-%d %H:%M:%S")
    os.makedirs(os.path.dirname(LOG_FILE), exist_ok=True)
    with open(LOG_FILE, "a") as f:
        f.write(f"[{timestamp}] [Listener] {msg}\n")
    print(f"[{timestamp}] [Listener] {msg}", flush=True)

def trigger_update(source_event):
    global last_trigger_time
    now = time.time()
    # Debounce: avoid running duplicate checks within 45 seconds
    if now - last_trigger_time < 45:
        log(f"Ignored trigger '{source_event}' (debounced, ran {int(now - last_trigger_time)}s ago)")
        return
    
    last_trigger_time = now
    log(f"Triggering update check: Reason = {source_event}")
    
    env = dict(os.environ)
    env["DISPLAY"] = env.get("DISPLAY", ":0")
    env["DBUS_SESSION_BUS_ADDRESS"] = env.get("DBUS_SESSION_BUS_ADDRESS", f"unix:path=/run/user/{os.getuid()}/bus")
    
    subprocess.Popen([GUI_SCRIPT, "--fullscreen", f"--reason={source_event}"], env=env)

def on_prepare_for_sleep(sleeping):
    if not sleeping:
        log("System wake signal received from systemd-logind.")
        time.sleep(2)
        trigger_update("wake_from_suspend")

def on_upower_properties_changed(interface, changed_props, invalidated_props):
    global was_lid_closed
    if "LidIsClosed" in changed_props:
        is_closed = bool(changed_props["LidIsClosed"])
        if is_closed:
            was_lid_closed = True
            log("Lid closed detected.")
        else:
            log("Lid opened detected!")
            if was_lid_closed:
                was_lid_closed = False
                time.sleep(2)
                trigger_update("lid_opened_after_close")
            else:
                trigger_update("lid_opened")

def main():
    log("Starting Windows Update Event Listener (Sleep + Lid Open)...")

    # Run boot check first on startup
    try:
        subprocess.run([AGENT_SCRIPT, "--check-boot"], check=False)
    except Exception as e:
        log(f"Boot check error: {e}")

    DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()

    # 1. Listen for logind sleep / wake
    bus.add_signal_receiver(
        on_prepare_for_sleep,
        signal_name="PrepareForSleep",
        dbus_interface="org.freedesktop.login1.Manager",
        bus_name="org.freedesktop.login1"
    )

    # 2. Listen for UPower Lid changes
    bus.add_signal_receiver(
        on_upower_properties_changed,
        signal_name="PropertiesChanged",
        dbus_interface="org.freedesktop.DBus.Properties",
        bus_name="org.freedesktop.UPower",
        path="/org/freedesktop/UPower"
    )

    log("Listening for system wake and lid open events.")
    loop = GLib.MainLoop()
    try:
        loop.run()
    except KeyboardInterrupt:
        log("Listener stopped by user.")

if __name__ == "__main__":
    main()
