#!/usr/bin/env bash
# Automatic updates of the easyset package itself (root). Nothing else is updated from here.
#   auto-update.sh setup    called when the package is installed: add the signed apt repo, start the timer
#   auto-update.sh run      called once a day by easyset-update.timer: install a newer easyset, if there is one
#   auto-update.sh remove   called when the package is removed
# Turn it off with AUTO_UPDATE=0 in /etc/easyset/easyset.conf.
set -euo pipefail

ROOT="${ES_ROOT:-}"     # tests only
REPO="https://hyydra.github.io/easyset-linux"
KEYRING=/usr/share/keyrings/easyset-archive-keyring.gpg
LIST="$ROOT/etc/apt/sources.list.d/easyset-auto.list"
TIMER=easyset-update.timer

enabled() {
    AUTO_UPDATE=1
    # shellcheck disable=SC1091
    if [ -r "$ROOT/etc/easyset/easyset.conf" ]; then . "$ROOT/etc/easyset/easyset.conf"; fi
    [ "$AUTO_UPDATE" = 1 ]
}

# The file that already has the repo, also when the user added it by hand (README): the same repo twice
# with another key file makes apt refuse all sources.
source_file() {
    grep -lsE "^[^#]*hyydra\.github\.io/easyset-linux" "$ROOT/etc/apt/sources.list" \
        "$ROOT"/etc/apt/sources.list.d/*.list "$ROOT"/etc/apt/sources.list.d/*.sources 2>/dev/null | head -1 || true
}

setup() {
    command -v apt-get >/dev/null 2>&1 || return 0
    if ! enabled; then
        systemctl disable --now "$TIMER" >/dev/null 2>&1 || true
        echo "easyset: automatic updates are off (AUTO_UPDATE=0)"
        return 0
    fi
    if [ -z "$(source_file)" ]; then
        mkdir -p "${LIST%/*}"
        printf '# added by the easyset package, removed with it\ndeb [signed-by=%s] %s stable main\n' "$KEYRING" "$REPO" > "$LIST"
        chmod 644 "$LIST"
    fi
    systemctl daemon-reload >/dev/null 2>&1 || true
    systemctl enable --now "$TIMER" >/dev/null 2>&1 || true
    echo "easyset: new versions install themselves once a day (off: AUTO_UPDATE=0 in /etc/easyset/easyset.conf)"
}

run() {
    enabled || { echo "automatic updates are off"; return 0; }
    local src opts=(-o DPkg::Lock::Timeout=600)
    src="$(source_file)"
    [ -n "$src" ] || { echo "the easyset apt repo is not configured"; return 0; }
    # look only at our own repo: the others are the system's business
    # Error-Mode=any: without network apt only warns, but the service has to know that it must try again
    case "$src" in
        *.list) apt-get "${opts[@]}" -o APT::Update::Error-Mode=any -o Dir::Etc::sourcelist="$src" -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0 update ;;
        *)      apt-get "${opts[@]}" update ;;
    esac
    # keep the user's own version of a config file: nobody is there to answer the question
    DEBIAN_FRONTEND=noninteractive apt-get "${opts[@]}" -y -o Dpkg::Options::=--force-confdef \
        -o Dpkg::Options::=--force-confold install --only-upgrade easyset
}

remove() {
    systemctl disable --now "$TIMER" >/dev/null 2>&1 || true
    rm -f "$LIST"
}

main() {
    case "${1:-}" in
        setup|run|remove) "$1" ;;
        *) echo "Usage: ${0##*/} setup|run|remove" >&2; return 1 ;;
    esac
}
main "$@"; exit    # read to the end before running: an update replaces this file
