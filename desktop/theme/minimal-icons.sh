#!/usr/bin/env bash
# Minimalist icon set (outline, rounded caps, 24px grid), generated from make-icons.py.
# Two variants are installed as user icon themes (no root):
#   easylinux        - dark icons  (used in LIGHT mode, so icons show dark on light bg)
#   easylinux-white  - white icons (used in DARK  mode, so icons show white on dark bg)
# Each inherits the main icon theme (elementary) and only overrides covered names.
#   minimal-icons.sh           generate and install
#   minimal-icons.sh --undo    remove them
set -euo pipefail

BASE="${XDG_DATA_HOME:-$HOME/.local/share}/icons"
DIR_DARK="$BASE/easylinux"          # dark icons (for light mode)
DIR_LIGHT="$BASE/easylinux-white"   # white icons (for dark mode)
PARENT="${EASYLINUX_ICON_PARENT:-elementary}"

# One run at a time: the installer and the enforce timer can start this script together, and both
# would build in the same .new folders. The lock ends with the script, also when it is killed.
mkdir -p "$BASE"
exec 9> "$BASE/.easylinux-icons.lock"
flock -w 120 9 || { echo "[-] Another icon build is still running; try again later" >&2; exit 1; }

if [ "${1:-}" = --undo ]; then
    rm -rf "$DIR_DARK" "$DIR_LIGHT"
    echo "[✓] Minimalist icons removed"
    exit 0
fi

echo "==> Minimalist icons"
command -v python3 >/dev/null 2>&1 || { echo "[skip] python3 not found"; exit 0; }
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MAKE="$SELF_DIR/make-icons.py"
if [ ! -f "$MAKE" ]; then
    echo "[skip] make-icons.py not found next to script (needed to build icon theme)"
    exit 0
fi

build_variant() {
    # Build next to the installed theme and swap it in only when something changed, so programs
    # that are starting right now (this runs at every login) never find an empty or half-built theme.
    local FINAL="$1" INK="$2" NAME="$3" COMMENT="$4"
    local DIR="$FINAL.new"
    rm -rf "$DIR"; mkdir -p "$DIR/status/scalable" "$DIR/status/symbolic" "$DIR/places/scalable" "$DIR/devices/scalable" "$DIR/scalable"

    python3 -I - "$DIR" "$INK" <<'PY'
import os, sys
out, INK = sys.argv[1], sys.argv[2]
BOLT = "12.8,4.6 7.2,12.6 11,12.6 10.2,19.4 16.2,10.8 12.2,10.8"

def svg(percent, charging, symbolic=False, missing=False):
    ink = INK
    parts = ['<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">']
    if charging and not missing:
        parts.append('<mask id="gap"><rect width="24" height="24" fill="#fff"/>'
                     '<polygon points="%s" fill="#000" stroke="#000" stroke-width="2.6" stroke-linejoin="round"/></mask>' % BOLT)
        parts.append('<g mask="url(#gap)">')
    parts += ['<rect x="1.5" y="6.5" width="18" height="11" rx="2.5" fill="none" stroke="%s" stroke-width="1.5"/>' % ink,
              '<rect x="20.5" y="10" width="2" height="4" rx="1" fill="%s"/>' % ink]
    if missing:
        parts.append('<path d="M7 9.5l7 5M14 9.5l-7 5" stroke="%s" stroke-width="1.4" stroke-linecap="round"/>' % ink)
    elif percent > 0:
        w = max(1.2, 14.0 * percent / 100.0)
        parts.append('<rect x="3.5" y="8.5" width="%.2f" height="7" rx="1" fill="%s"/>' % (w, ink))
    if charging and not missing:
        parts.append('</g>')
        parts.append('<polygon points="%s" fill="%s" stroke="%s" stroke-width=".6" stroke-linejoin="round"/>' % (BOLT, ink, ink))
    parts.append('</svg>')
    return "\n".join(parts) + "\n"

def write(sub, name, text):
    with open(os.path.join(out, "status", sub, name + ".svg"), "w") as f:
        f.write(text)

named = {"empty": 0, "caution": 15, "low": 35, "good": 70, "full": 100}
for n, p in named.items():
    write("scalable", "battery-%s" % n, svg(p, False))
    write("scalable", "battery-%s-charging" % n, svg(p, True))
# the names the xfce4-battery-plugin panel plugin asks for
for n, pc in {"critical": 10, "low": 30, "ok": 70, "full": 100}.items():
    write("scalable", "xfce4-battery-%s" % n, svg(pc, False))
    write("scalable", "xfce4-battery-%s-charging" % n, svg(pc, True))
write("scalable", "battery-full-charged", svg(100, True))
write("scalable", "battery-missing", svg(0, False, missing=True))
for lvl in range(0, 101, 10):
    write("symbolic", "battery-level-%d-symbolic" % lvl, svg(lvl, False, True))
    write("symbolic", "battery-level-%d-charging-symbolic" % lvl, svg(lvl, True, True))
write("symbolic", "battery-level-100-charged-symbolic", svg(100, True, True))
write("symbolic", "battery-missing-symbolic", svg(0, False, True, missing=True))
PY

    python3 -I "$MAKE" "$DIR" --ink "$INK" --weather --originals >/dev/null
    # the weather panel plugin has its own icon-theme folder (PNGs with a transparent background)
    if [ -d "$DIR/weather" ]; then
        W="${XDG_CONFIG_HOME:-$HOME/.config}/xfce4/weather/icons/$NAME"
        mkdir -p "$(dirname "$W")"; rm -rf "$W"; mv "$DIR/weather" "$W"
    fi

    cat > "$DIR/index.theme" <<EOF
[Icon Theme]
Name=$NAME
Comment=$COMMENT
Inherits=$PARENT,hicolor
Directories=scalable,status/scalable,status/symbolic

[status/scalable]
Size=48
MinSize=8
MaxSize=512
Type=Scalable
Context=Status

[status/symbolic]
Size=16
MinSize=8
MaxSize=512
Type=Scalable
Context=Status

[scalable]
Size=48
MinSize=8
MaxSize=512
Type=Scalable
Context=Applications
EOF
    gtk-update-icon-cache -f -t "$DIR" >/dev/null 2>&1 || true

    if [ -d "$FINAL" ] && diff -rq -x icon-theme.cache "$DIR" "$FINAL" >/dev/null 2>&1; then
        rm -rf "$DIR"
    else
        # move the old theme aside first, so that it is missing only for a moment
        rm -rf "$FINAL.old"
        [ ! -d "$FINAL" ] || mv "$FINAL" "$FINAL.old"
        mv "$DIR" "$FINAL"
        rm -rf "$FINAL.old"
    fi
}

# Dark icons for light mode, white icons for dark mode.
build_variant "$DIR_DARK" "#2e3436" "easylinux" "Minimalist dark icons on top of $PARENT (for light mode)"
build_variant "$DIR_LIGHT" "#ffffff" "easylinux-white" "Minimalist white icons on top of $PARENT (for dark mode)"

# window frame with the same line buttons (xfwm4); needs the Yaru frames from yaru-theme
if [ -f "$SELF_DIR/make-xfwm4-theme.py" ]; then
    python3 -I "$SELF_DIR/make-xfwm4-theme.py" "$HOME/.themes" 2>/dev/null || echo "[skip] window frame theme not built"
fi

# windows that are already open take the rebuilt icons too
if [ -z "${ES_TEST:-}" ] && [ -f "$SELF_DIR/refresh-window-icons.py" ] && command -v xfconf-query >/dev/null 2>&1; then
    current="$(xfconf-query -c xsettings -p /Net/IconThemeName 2>/dev/null || true)"
    case "$current" in easylinux|easylinux-white) timeout 20 python3 -I "$SELF_DIR/refresh-window-icons.py" "$current" 2>/dev/null || true ;; esac
fi

echo "[✓] $(find "$DIR_DARK" -name '*.svg' | wc -l) dark + $(find "$DIR_LIGHT" -name '*.svg' | wc -l) white icons (themes: easylinux / easylinux-white), inherits $PARENT"
