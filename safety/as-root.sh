# shellcheck shell=bash
# as_root <command...>: run one command as root. Sourced by install.sh and by the modules that need root
# for a single step.
# In a graphical session this shows the polkit administrator prompt (like Windows UAC), otherwise sudo asks
# in the terminal. A cancelled prompt is a "no": there is no second try with sudo.
#   - a script of the installed package goes through the easyset polkit action, which only runs root-owned
#     scripts of its own install directory and remembers the password for a few minutes
#   - a system command (apt-get, fwupdmgr ...) goes through plain pkexec
#   - a script of a git checkout is writable by the user, so it keeps using sudo
# EASYLINUX_NO_POLKIT=1 forces sudo.
ES_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
POLKIT_POLICY="${EASYLINUX_POLKIT_POLICY:-/usr/share/polkit-1/actions/org.easyset.policy}"

as_root() {
    if [ "$(id -u)" -eq 0 ]; then "$@"; return; fi
    if [ -z "${EASYLINUX_NO_POLKIT:-}" ] && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] \
       && command -v pkexec >/dev/null 2>&1; then
        if [ "$1" != bash ]; then pkexec "$@"; return; fi
        if [ -f "$POLKIT_POLICY" ] && [ "$(stat -c %U "$ES_ROOT_DIR")" = root ] && [ ! -w "$ES_ROOT_DIR" ]; then
            local script="${2#"$ES_ROOT_DIR"/}" exe
            exe="$(grep -o '[^>]*/bin/easyset<' "$POLKIT_POLICY" | head -1)"; exe="${exe%<}"
            if [ "$script" != "$2" ] && [ -x "$exe" ]; then
                pkexec "$exe" --as-root "$script" "${@:3}"
                return
            fi
        fi
    fi
    sudo "$@"
}
