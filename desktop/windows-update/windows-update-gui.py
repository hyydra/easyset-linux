#!/usr/bin/env python3
"""
EasyLinux - Ultra Minimalist Update Screen
Displays ONLY:
 - Spinner
 - "Frissítés"
 - "XX%"
"""

import sys
import os
import time
import threading
import subprocess
import re

import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gtk, Gdk, GLib

STATE_FILE = os.path.expanduser("~/.local/share/windows-update-state.json")
LOG_FILE = os.path.expanduser("~/.local/share/windows-update.log")

CSS_DATA = b"""
window {
    background: radial-gradient(circle at center, #005a9e 0%, #001f3f 100%);
    color: #ffffff;
    font-family: 'Segoe UI', 'Ubuntu', 'Cantarell', 'Sans-Serif';
}

.title-text {
    font-size: 48px;
    font-weight: 600;
    color: #ffffff;
    margin-bottom: 8px;
}

.pct-text {
    font-size: 36px;
    font-weight: 400;
    color: #e2e8f0;
    margin-bottom: 24px;
}

progressbar trough {
    background-color: rgba(255, 255, 255, 0.15);
    border-radius: 6px;
    min-height: 8px;
}

progressbar progress {
    background: #ffffff;
    border-radius: 6px;
    min-height: 8px;
}

.btn-action {
    background: #ffffff;
    color: #005a9e;
    font-weight: bold;
    font-size: 16px;
    border-radius: 6px;
    padding: 12px 32px;
    border: none;
    margin-top: 24px;
}
.btn-action:hover {
    background: #e2e8f0;
}
"""

class WindowsUpdateWindow(Gtk.Window):
    def __init__(self, is_fullscreen=True, reason="manual"):
        super().__init__(title="Frissítés")
        self.set_default_size(800, 500)
        self.set_position(Gtk.WindowPosition.CENTER)
        self.is_fullscreen = is_fullscreen
        if self.is_fullscreen:
            self.fullscreen()

        self.reason = reason
        self.total_packages = 0
        self.reboot_needed = False

        self.setup_ui()
        self.start_worker_thread()

    def setup_ui(self):
        style_provider = Gtk.CssProvider()
        style_provider.load_from_data(CSS_DATA)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(),
            style_provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

        main_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=20)
        main_box.set_valign(Gtk.Align.CENTER)
        main_box.set_halign(Gtk.Align.CENTER)
        main_box.set_margin_top(60)
        main_box.set_margin_bottom(60)
        main_box.set_margin_start(60)
        main_box.set_margin_end(60)
        self.add(main_box)

        # Center Spinner / Icon
        self.icon_label = Gtk.Label()
        self.icon_label.set_no_show_all(True)
        main_box.pack_start(self.icon_label, False, False, 0)

        self.spinner = Gtk.Spinner()
        self.spinner.set_size_request(80, 80)
        self.spinner.start()
        main_box.pack_start(self.spinner, False, False, 16)

        # "Frissítés"
        self.title_label = Gtk.Label(label="Frissítés")
        self.title_label.get_style_context().add_class("title-text")
        main_box.pack_start(self.title_label, False, False, 0)

        # "XX%"
        self.pct_label = Gtk.Label(label="0%")
        self.pct_label.get_style_context().add_class("pct-text")
        main_box.pack_start(self.pct_label, False, False, 0)

        # Minimal progress bar
        self.progress_bar = Gtk.ProgressBar()
        self.progress_bar.set_size_request(420, 8)
        self.progress_bar.set_fraction(0.02)
        main_box.pack_start(self.progress_bar, False, False, 8)

        # Action Button (only on finish if reboot required)
        self.btn_action = Gtk.Button(label="Újraindítás")
        self.btn_action.get_style_context().add_class("btn-action")
        self.btn_action.set_no_show_all(True)
        self.btn_action.connect("clicked", self.on_action_clicked)
        main_box.pack_start(self.btn_action, False, False, 10)

    def update_progress(self, pct, fraction=None):
        def _do():
            self.pct_label.set_text(f"{pct}%")
            if fraction is not None:
                self.progress_bar.set_fraction(min(1.0, max(0.0, fraction)))
        GLib.idle_add(_do)

    def on_action_clicked(self, btn):
        if self.reboot_needed:
            subprocess.run(["systemctl", "reboot"], check=False)
        else:
            Gtk.main_quit()

    def start_worker_thread(self):
        worker = threading.Thread(target=self.run_update_logic, daemon=True)
        worker.start()

    def run_update_logic(self):
        # 1. Wait for network quietly
        waited = 0
        while True:
            res = subprocess.run(["ping", "-c", "1", "-W", "2", "1.1.1.1"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if res.returncode == 0:
                break
            time.sleep(2)
            waited += 2
            if waited >= 30:
                self.show_completion(success=False, error_msg="Nincs hálózat")
                return

        self.update_progress(10, 0.10)

        # 2. Refresh APT index
        subprocess.run(
            ["sudo", "-n", "apt-get", "-o", "DPkg::Lock::Timeout=60", "update"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
        )

        self.update_progress(25, 0.25)

        # 3. Check upgradable count
        upgradable_proc = subprocess.run(
            ["apt", "list", "--upgradable"],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True
        )
        upgradable_lines = [
            l for l in upgradable_proc.stdout.splitlines()
            if l and not l.startswith("Listing") and not l.startswith("Keresés")
        ]
        self.total_packages = len(upgradable_lines)

        if self.total_packages == 0:
            self.show_completion(success=True, no_updates=True)
            return

        current_kernel = subprocess.check_output(["uname", "-r"], text=True).strip()
        target_kernel = "new-kernel" if any("linux-" in l for l in upgradable_lines) else ""

        try:
            with open(STATE_FILE, "w") as sf:
                sf.write(f'{{\n  "status": "UPDATING",\n  "started_at": "{time.strftime("%Y-%m-%dT%H:%M:%S")}",\n  "package_count": {self.total_packages},\n  "original_kernel": "{current_kernel}",\n  "target_kernel": "{target_kernel}"\n}}\n')
        except Exception:
            pass

        self.update_progress(35, 0.35)

        # 4. Perform dist-upgrade
        upgrade_cmd = [
            "sudo", "-n", "apt-get",
            "-o", "DPkg::Lock::Timeout=120",
            "-o", "APT::Keep-Downloaded-Packages=false",
            "-y", "dist-upgrade"
        ]
        env = dict(os.environ, DEBIAN_FRONTEND="noninteractive")

        upgrade_proc = subprocess.Popen(
            upgrade_cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            env=env
        )

        pkg_pattern = re.compile(r"(Get:\d+|Preparing to unpack|Unpacking|Setting up)\s+")
        processed_count = 0

        for line in upgrade_proc.stdout:
            if pkg_pattern.search(line):
                processed_count += 1
                if self.total_packages > 0:
                    fraction = 0.35 + (0.58 * (min(processed_count, self.total_packages * 2) / (self.total_packages * 2)))
                else:
                    fraction = 0.60
                pct = int(fraction * 100)
                self.update_progress(pct, fraction)

        upgrade_proc.wait()

        # 5. Flatpaks
        if subprocess.run(["which", "flatpak"], stdout=subprocess.DEVNULL).returncode == 0:
            self.update_progress(95, 0.95)
            subprocess.run(["flatpak", "update", "-y"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

        # 6. Check results
        if upgrade_proc.returncode != 0:
            # Auto rollback
            self.update_ui_error("Visszaállítás")
            subprocess.run(["sudo", "-n", "dpkg", "--configure", "-a"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            subprocess.run(["sudo", "-n", "apt-get", "-f", "install", "-y"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

            try:
                with open(STATE_FILE, "r") as sf:
                    s = sf.read()
                s = s.replace('"status": "UPDATING"', '"status": "INSTALL_FAILED_ROLLEDBACK"')
                with open(STATE_FILE, "w") as sf:
                    sf.write(s)
            except Exception:
                pass

            self.show_completion(success=False, error_msg="Hiba")
            return

        # SUCCESS
        self.update_progress(100, 1.0)
        self.reboot_needed = os.path.exists("/var/run/reboot-required")

        try:
            with open(STATE_FILE, "r") as sf:
                s = sf.read()
            status_text = "PENDING_BOOT_VERIFICATION" if self.reboot_needed else "COMPLETED"
            s = s.replace('"status": "UPDATING"', f'"status": "{status_text}"')
            with open(STATE_FILE, "w") as sf:
                sf.write(s)
        except Exception:
            pass

        self.show_completion(success=True, reboot=self.reboot_needed)

    def update_ui_error(self, title):
        def _do():
            self.title_label.set_text(title)
        GLib.idle_add(_do)

    def show_completion(self, success=True, reboot=False, error_msg=None, no_updates=False):
        def _do():
            self.spinner.stop()
            self.spinner.hide()
            self.icon_label.show()

            if success:
                self.icon_label.set_markup("<span font='48' foreground='#ffffff'>✓</span>")
                if reboot:
                    self.title_label.set_text("Újraindítás...")
                    self.pct_label.set_text("100%")
                    self.countdown = 3
                    def _reboot_tick():
                        if self.countdown > 0:
                            self.pct_label.set_text(f"{self.countdown}")
                            self.countdown -= 1
                            return True
                        else:
                            subprocess.run(["systemctl", "reboot"], check=False)
                            return False
                    GLib.timeout_add_seconds(1, _reboot_tick)
                else:
                    self.title_label.set_text("Kész")
                    self.pct_label.set_text("100%")
                    GLib.timeout_add_seconds(3, Gtk.main_quit)
            else:
                self.icon_label.set_markup("<span font='48' foreground='#fca5a5'>⚠</span>")
                self.title_label.set_text("Visszaállítás")
                self.pct_label.set_text(error_msg or "Hiba")
                self.btn_action.set_label("Bezárás")
                self.btn_action.show()

        GLib.idle_add(_do)

def main():
    reason = "manual"
    fullscreen = True

    for arg in sys.argv[1:]:
        if arg == "--windowed":
            fullscreen = False
        elif arg.startswith("--reason="):
            reason = arg.split("=", 1)[1]

    win = WindowsUpdateWindow(is_fullscreen=fullscreen, reason=reason)
    win.connect("destroy", Gtk.main_quit)
    win.show_all()
    Gtk.main()

if __name__ == "__main__":
    main()
