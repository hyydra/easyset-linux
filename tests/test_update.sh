#!/usr/bin/env bash
# Update manager logic, with stand-ins for apt-get, dpkg, pkexec, flatpak and notify-send.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
command -v python3 >/dev/null || { echo "  skip (python3 not installed)"; exit 0; }
sandbox
U="$TEST_ROOT/desktop/windows-update"
export CALLS="$SB/calls" EASYLINUX_UPDATE_DIR="$SB/data" EASYLINUX_REBOOT_FILE="$SB/reboot" \
       EASYLINUX_BOOT_DIR="$SB/boot" EASYLINUX_BOOT_ID_FILE="$SB/boot-id" PYTHONDONTWRITEBYTECODE=1
mkdir -p "$SB/boot"; echo boot-1 > "$SB/boot-id"; : > "$CALLS"
stub() { printf '#!/bin/sh\n%s\n' "$2" > "$SB/bin/$1"; chmod +x "$SB/bin/$1"; }
# shellcheck disable=SC2016
stub pkexec 'echo "pkexec $*" >> "$CALLS"; [ -z "$NEW_KERNEL" ] || : > "$EASYLINUX_BOOT_DIR/vmlinuz-$NEW_KERNEL"; exit "${PKEXEC_RC:-0}"'
# shellcheck disable=SC2016
stub apt-get 'echo "apt-get $*" >> "$CALLS"
case "$*" in
    check) exit "${CHECK_RC:-0}" ;;
    "-s "*) printf "NOTE: simulation\nInst foo [1] (2 repo)\nInst linux-image-x (1 repo)\nConf foo (2 repo)\n"; exit "${SIM_RC:-0}" ;;
    *) exit "${APT_RC:-0}" ;;
esac'
# shellcheck disable=SC2016
stub dpkg 'echo "dpkg $*" >> "$CALLS"; exit "${DPKG_RC:-0}"'
# shellcheck disable=SC2016
stub flatpak 'echo "flatpak $*" >> "$CALLS"; exit "${FLATPAK_RC:-0}"'
# shellcheck disable=SC2016
stub notify-send '[ "$1" = --help ] && { echo "$NS_HELP"; exit 0; }
echo "notify $*" >> "$CALLS"'
# shellcheck disable=SC2016
stub systemd-inhibit '[ -z "$NO_INHIBIT" ] || exit 1; echo "inhibit" >> "$CALLS"; while [ "${1#--}" != "$1" ]; do shift; done; exec "$@"'
stub sudo 'echo "SUDO USED" >> "$CALLS"; exit 1'
export PATH="$SB/bin:$PATH"

echo "-- python logic"
PYTHONPATH="$U" python3 - > "$SB/out" 2>&1 <<'PY'
import os, time
import windows_update_core as c

def check(name, cond): print(("ok " if cond else "FAIL ") + name)
def calls(): return open(os.environ["CALLS"]).read()
def reset(**env):
    open(os.environ["CALLS"], "w").close()
    for k in ("PKEXEC_RC", "SIM_RC", "FLATPAK_RC", "NEW_KERNEL"): os.environ.pop(k, None)
    os.environ.update(env)
def error(func, *a):
    try: func(*a)
    except c.UpdateError as e: return e
def boot(x): open(c.BOOT_ID_FILE, "w").write(x)

reset(); c.notify("T", "M")
check("plain popup where notify-send has no buttons", "notify" in calls() and "--action" not in calls())
reset(NS_HELP="  -A, --action=[NAME=]Text"); c.notify("T", "M")
for _ in range(50):
    if calls(): break
    time.sleep(0.1)
check("popup has a Dismiss button", "--action=dismiss=Dismiss" in calls())
os.environ.pop("NS_HELP")

reset()
check("plan lists only packages to install", c.plan() == ["foo", "linux-image-x"])
check("plan needs no root", "pkexec" not in calls())
reset(SIM_RC="100"); check("failed simulation is an error, not 'up to date'", type(error(c.plan)) is c.UpdateError)
check("failed background check does not prompt", c.should_prompt() is False)
reset(); c.refresh()
check("refresh uses pkexec and strict errors", "pkexec" in calls() and "Error-Mode=any" in calls())
reset(PKEXEC_RC="100"); check("failed refresh is an error, not 'up to date'", type(error(c.refresh)) is c.UpdateError)
for rc in ("126", "127"):
    reset(PKEXEC_RC=rc); check(f"pkexec {rc} means no permission", type(error(c.install, 1)) is c.Cancelled)
    check(f"pkexec {rc}: no state left, no flatpak", not os.path.exists(c.STATE_FILE) and "flatpak" not in calls())
which = c.shutil.which; c.shutil.which = lambda _x: None
check("missing pkexec is an error (no sudo fallback)", type(error(c.refresh)) is c.UpdateError)
c.shutil.which = which

reset()
check("no restart needed", c.install(2) == {"restart": False, "flatpak_ok": True} and c.load_state()["status"] == "COMPLETED")
reset(FLATPAK_RC="1"); check("flatpak failure is reported", c.install(2)["flatpak_ok"] is False)
for rc in ("20", "21"):
    reset(PKEXEC_RC=rc); e = str(error(c.install, 2))
    check(f"install exit {rc} is reported as failed without rollback", "Nothing was rolled back" in e and c.load_state()["status"] == "FAILED")
    check(f"install exit {rc}: flatpak is not run", "flatpak" not in calls())
check("exit 21 says how to repair", "dpkg --configure -a" in e)

check("kernels are sorted by number", c.newest({"6.8.0-99-generic", "6.8.0-151-generic", "6.8.0-100-generic"}) == "6.8.0-151-generic")
check("no kernels", c.newest(set()) == "")
open(c.REBOOT_FILE, "w").close()
open(os.path.join(c.BOOT_DIR, "vmlinuz-9.9.9-1-generic"), "w").close()
reset(NEW_KERNEL="6.8.0-200-generic")
check("restart is reported", c.install(2)["restart"] is True)
check("expected kernel is the one that was added", c.load_state()["expected_kernel"] == "6.8.0-200-generic")
reset(); c.install(1)
check("a second update keeps the expected kernel", c.load_state()["expected_kernel"] == "6.8.0-200-generic")
before = c.load_state(); reset(PKEXEC_RC="126"); error(c.install, 1)
check("cancelling keeps a pending restart", c.load_state() == before)
check("nothing restarts or suspends", "reboot" not in calls() and "suspend" not in calls())

reset(); c.check_boot()
check("same boot: still pending", c.load_state()["status"] == "RESTART_PENDING" and "notify" not in calls())
boot("boot-2"); c.check_boot()
check("wrong kernel is reported", c.load_state()["status"] == "KERNEL_MISMATCH" and "Different kernel" in calls())
for expected in (os.uname().release, ""):
    c.save_state(status="RESTART_PENDING", boot_id="boot-1", expected_kernel=expected); c.check_boot()
    check(f"restart confirmed (expected kernel: {bool(expected)})", c.load_state()["status"] == "COMPLETED")
c.save_state(status="INSTALLING", boot_id="boot-1"); c.check_boot()
check("interrupted update is reported", c.load_state()["status"] == "INTERRUPTED")
reset(); c.save_state(status="PENDING_BOOT_VERIFICATION", original_kernel="x", target_kernel=""); c.check_boot()
check("old record is closed without a false alarm", c.load_state()["status"] == "UNVERIFIED" and "notify" not in calls())
open(c.STATE_FILE, "w").write("{broken"); c.check_boot()
check("damaged state file is ignored", c.load_state() == {})

check("prompts when updates are known", c.should_prompt() is True)
c.mark_prompted()
check("does not prompt twice in a day", c.should_prompt() is False)
check("prompts again after a day", c.should_prompt(time.time() + c.PROMPT_INTERVAL + 5) is True)
check("a clock set back does not block prompts", c.should_prompt(time.time() - 9999) is True)
open(os.environ["CALLS"] + ".script", "w").write(c.INSTALL_SCRIPT)
print("END")
PY
while IFS= read -r line; do
    case "$line" in "ok "*) ok "${line#ok }" ;; END) ;; *) bad "${line#FAIL }" ;; esac
done < "$SB/out"
assert_contains "$SB/out" "END" "all python checks ran"
assert_lacks "$CALLS" "SUDO USED" "sudo is never used"

echo "-- root install script"
SH="$(command -v dash || command -v sh)"
root() { : > "$CALLS"; "$SH" -c "$(cat "$CALLS.script")" >/dev/null 2>&1; echo $?; }
assert_eq "$(root)" 0 "success exits 0"
assert_contains "$CALLS" "--with-new-pkgs upgrade" "upgrade adds packages"
assert_lacks "$CALLS" "dist-upgrade" "packages are never removed"
assert_contains "$CALLS" "force-confold" "existing configuration files are kept"
assert_contains "$CALLS" "inhibit" "sleep and shutdown are blocked"
assert_lacks "$CALLS" "dpkg --force" "no repair after a success"
assert_eq "$(NO_INHIBIT=1 root)" 0 "works where inhibiting does not"
assert_eq "$(APT_RC=100 root)" 20 "failed, but packages are consistent"
assert_eq "$(grep -c 'upgrade$' "$CALLS")" 1 "a failed upgrade is not run twice"
assert_eq "$(APT_RC=100 DPKG_RC=1 root)" 21 "failed and dpkg could not finish"
assert_eq "$(APT_RC=100 CHECK_RC=100 root)" 21 "failed and apt-get check found problems"

echo "-- source rules"
for f in "$U"/*; do
    [ -f "$f" ] || continue
    n="${f##*/}"
    if LC_ALL=C grep -q '[^ -~[:space:]]' <(sed 's/\[✓\]//' "$f"); then bad "$n is plain English text"; else ok "$n is plain English text"; fi
    case "$f" in
        *.py) if python3 -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' "$f"; then ok "syntax $n"; else bad "syntax $n"; fi ;;
    esac
done
assert_lacks "$U/windows-update-gui.py" "sudo" "window does not use sudo"
assert_lacks "$U/windows-update-listener.py" "systemctl" "listener cannot restart or suspend"
assert_contains "$U/windows-update-agent.service" "KillMode=process" "stopping the listener does not kill an update"
env -u DISPLAY -u WAYLAND_DISPLAY bash "$U/windows-update-agent.sh" --now >/dev/null 2>&1
assert_eq "$?" 1 "without a desktop nothing is installed"
finish
