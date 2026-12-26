#!/usr/bin/env python3
"""Update logic for the easyset update manager (no GUI imports, so it can be tested).

Nothing here restarts the machine or installs anything on its own: the GUI calls
refresh() and install() only after the user agrees. Root steps always go through
pkexec (password prompt); there is deliberately no sudo fallback.
"""
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import time

DATA_DIR = os.environ.get("EASYLINUX_UPDATE_DIR") or os.path.expanduser("~/.local/share")
STATE_FILE = os.path.join(DATA_DIR, "windows-update-state.json")
LOG_FILE = os.path.join(DATA_DIR, "windows-update.log")
PROMPT_FILE = os.path.join(DATA_DIR, "windows-update-last-prompt")
REBOOT_FILE = os.environ.get("EASYLINUX_REBOOT_FILE", "/var/run/reboot-required")
BOOT_DIR = os.environ.get("EASYLINUX_BOOT_DIR", "/boot")
BOOT_ID_FILE = os.environ.get("EASYLINUX_BOOT_ID_FILE", "/proc/sys/kernel/random/boot_id")
PROMPT_INTERVAL = 24 * 3600

# Error-Mode=any: without it apt-get reports success even if a download failed.
REFRESH_CMD = ["/usr/bin/apt-get", "-o", "DPkg::Lock::Timeout=60",
               "-o", "APT::Update::Error-Mode=any", "update"]

# Passed to the root shell as text, never as a file: a user-writable script must not
# be run as root. "upgrade --with-new-pkgs" can add packages (new kernels) but never
# removes any. Existing configuration files are kept.
# Exit codes: 0 = installed, 20 = failed but packages are consistent, 21 = needs repair.
INSTALL_SCRIPT = r"""
export DEBIAN_FRONTEND=noninteractive
set -- apt-get -y -o DPkg::Lock::Timeout=120 \
    -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold \
    --with-new-pkgs upgrade
inhibit() {
    systemd-inhibit --what=shutdown:sleep:handle-lid-switch --mode=block \
        --who="easyset update" --why="Installing system updates" "$@"
}
if inhibit true 2>/dev/null; then inhibit "$@"; else "$@"; fi && exit 0
echo "Update failed; finishing any half-configured packages."
if dpkg --force-confdef --force-confold --configure -a && apt-get check; then exit 20; fi
exit 21
"""


class UpdateError(Exception):
    """A failure with a message that can be shown to the user."""


class Cancelled(UpdateError):
    """The administrator prompt was dismissed or refused."""


def log(message):
    os.makedirs(DATA_DIR, exist_ok=True)
    with open(LOG_FILE, "a", encoding="utf-8") as f:
        f.write(f"[{time.strftime('%Y-%m-%d %H:%M:%S')}] {message}\n")


def notify(title, message, urgency="normal"):
    """Popup with a Dismiss button (a plain one where notify-send has no buttons: libnotify before 0.8)."""
    args = ["--app-name=Windows Update", "--icon=easylinux-update", f"--urgency={urgency}", title, message]
    try:
        usage = subprocess.run(["notify-send", "--help"], check=False, capture_output=True, text=True).stdout
        if "--action" in usage:
            # it runs until the popup is closed, so do not wait for it
            subprocess.Popen(["notify-send", "--action=dismiss=Dismiss"] + args, stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        else:
            subprocess.run(["notify-send"] + args, check=False, stderr=subprocess.DEVNULL)
    except OSError:
        log(f"Notification not shown: {title}: {message}")


def run_logged(cmd):
    """Run cmd with its output going straight to the log file.

    A file rather than a pipe: if the window crashes, apt must not die of SIGPIPE.
    A new session: Ctrl+C in a terminal must not reach apt either.
    """
    log("Running: " + " ".join(cmd[:3]) + (" ..." if len(cmd) > 3 else ""))
    with open(LOG_FILE, "ab") as out:
        try:
            return subprocess.run(cmd, stdin=subprocess.DEVNULL, stdout=out,
                                  stderr=subprocess.STDOUT, start_new_session=True,
                                  check=False).returncode
        except OSError as e:
            raise UpdateError(f"Could not run {cmd[0]}: {e}") from e


def run_as_root(cmd):
    pkexec = shutil.which("pkexec")
    if not pkexec:
        raise UpdateError("The administrator prompt (pkexec) is not installed.")
    code = run_logged([pkexec, "--disable-internal-agent"] + cmd)
    if code == 126:
        raise Cancelled("Administrator permission was not given.")
    if code == 127:
        raise Cancelled("Could not get administrator permission.")
    return code


def refresh():
    if run_as_root(REFRESH_CMD) != 0:
        raise UpdateError("Could not check for updates. Check your connection and the log.")


def plan():
    """Packages that would be installed or upgraded, from the current package lists (no root)."""
    try:
        p = subprocess.run(["apt-get", "-s", "--with-new-pkgs", "upgrade"],
                           stdin=subprocess.DEVNULL, capture_output=True, text=True,
                           env=dict(os.environ, LC_ALL="C"), check=False)
    except OSError as e:
        raise UpdateError(f"Could not run apt-get: {e}") from e
    if p.returncode != 0:
        log("Simulation failed: " + p.stderr.strip())
        raise UpdateError("Could not work out which updates are available. See the log.")
    return re.findall(r"^Inst (\S+)", p.stdout, re.M)


def load_state():
    try:
        with open(STATE_FILE, encoding="utf-8") as f:
            state = json.load(f)
        return state if isinstance(state, dict) else {}
    except (OSError, ValueError):
        return {}


def save_state(**state):
    os.makedirs(DATA_DIR, exist_ok=True)
    tmp = STATE_FILE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(state, f, indent=2)
        f.write("\n")
    os.replace(tmp, STATE_FILE)


def boot_id():
    with open(BOOT_ID_FILE, encoding="utf-8") as f:
        return f.read().strip()


def installed_kernels():
    return {os.path.basename(p)[len("vmlinuz-"):]
            for p in glob.glob(os.path.join(BOOT_DIR, "vmlinuz-*"))}


def newest(kernels):
    def key(version):
        return [(1, int(x), "") if x.isdigit() else (0, 0, x) for x in re.findall(r"\d+|[a-z]+", version)]
    return max(kernels, key=key, default="")


def install(package_count):
    """Install the updates. Returns {"restart": bool, "flatpak_ok": bool} or raises UpdateError."""
    before, boot, old = installed_kernels(), boot_id(), load_state()
    # An earlier update in this same boot may already be waiting for a restart.
    waiting = old.get("status") == "RESTART_PENDING" and old.get("boot_id") == boot
    expected = old.get("expected_kernel", "") if waiting else ""
    common = {"boot_id": boot, "package_count": package_count,
              "started_at": time.strftime("%Y-%m-%dT%H:%M:%S")}

    save_state(status="INSTALLING", expected_kernel=expected, **common)
    try:
        code = run_as_root(["/bin/sh", "-c", INSTALL_SCRIPT])
    except UpdateError:
        # Nothing was installed: put the previous state back.
        if old:
            save_state(**old)
        else:
            os.remove(STATE_FILE)
        raise

    expected = newest(installed_kernels() - before) or expected
    restart = os.path.exists(REBOOT_FILE)
    if code != 0:
        save_state(status="FAILED", exit_code=code, expected_kernel=expected, **common)
        log(f"Update failed (exit code {code}). Nothing was rolled back.")
        if code == 20:
            raise UpdateError("The update failed. The package system is consistent, but some "
                              "updates may be installed and others not. Nothing was rolled back.")
        raise UpdateError("The update failed and the package system may need repair. Nothing was "
                          "rolled back. In a terminal, run: sudo dpkg --configure -a")

    save_state(status="RESTART_PENDING" if restart else "COMPLETED",
               expected_kernel=expected, **common)
    log("Package updates installed." + (" A restart is needed." if restart else ""))

    flatpak_ok = True
    if shutil.which("flatpak"):
        try:
            flatpak_ok = run_logged(["flatpak", "update", "-y", "--noninteractive"]) == 0
        except UpdateError as e:
            log(str(e))
            flatpak_ok = False
    return {"restart": restart, "flatpak_ok": flatpak_ok}


def check_boot():
    """After a restart, report what really happened to the last update."""
    state = load_state()
    status = state.get("status")
    if status in ("PENDING_BOOT_VERIFICATION", "UPDATING"):
        # Written by the old updater, which did not record enough to verify anything.
        log("Old update record cannot be verified; closing it.")
        save_state(**dict(state, status="UNVERIFIED"))
        return
    if status not in ("INSTALLING", "RESTART_PENDING") or state.get("boot_id") == boot_id():
        return
    if status == "INSTALLING":
        save_state(**dict(state, status="INTERRUPTED"))
        log("The last update was interrupted before it finished.")
        notify("Update interrupted", "The last update did not finish. In a terminal, run: "
               "sudo dpkg --configure -a", "critical")
        return
    running, expected = os.uname().release, state.get("expected_kernel", "")
    if expected and running != expected:
        save_state(**dict(state, status="KERNEL_MISMATCH"))
        log(f"Expected kernel {expected} after the restart, but {running} is running.")
        notify("Different kernel running", f"Expected {expected}, but {running} is running. "
               "The updater did not change or roll back anything.", "critical")
    else:
        save_state(**dict(state, status="COMPLETED"))
        log(f"Restart after the update confirmed. Kernel: {running}")
        notify("Update complete", f"Your computer restarted after the update. Kernel: {running}")


def should_prompt(now=None):
    """True if updates are known and the user has not been asked in the last day."""
    now = time.time() if now is None else now
    try:
        if 0 <= now - os.path.getmtime(PROMPT_FILE) < PROMPT_INTERVAL:
            return False
    except OSError:
        pass
    try:
        return bool(plan())
    except UpdateError as e:
        log(f"Background check failed: {e}")
        return False


def mark_prompted():
    os.makedirs(DATA_DIR, exist_ok=True)
    with open(PROMPT_FILE, "w", encoding="utf-8"):
        pass
    os.utime(PROMPT_FILE)


if __name__ == "__main__":
    if sys.argv[1:] == ["--check-boot"]:
        check_boot()
    else:
        sys.exit("Usage: windows_update_core.py --check-boot")
