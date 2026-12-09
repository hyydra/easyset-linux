#!/usr/bin/env bash
# Disable spellcheck / "Check Spelling" context-menu items where we can do it portably.
# There is no single global GTK switch; this covers common apps when their config backend exists.
set -euo pipefail

gset() { # schema key value
  command -v gsettings >/dev/null 2>&1 || return 0
  gsettings writable "$1" "$2" >/dev/null 2>&1 || return 0
  gsettings set "$1" "$2" "$3" >/dev/null 2>&1 || true
}

# Mousepad (XFCE text editor): disable the gspell plugin so right-click has no spellcheck.
# Preserve other enabled plugins if any.
if command -v gsettings >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1 \
  && gsettings writable org.xfce.mousepad.state.application enabled-plugins >/dev/null 2>&1; then
  cur="$(gsettings get org.xfce.mousepad.state.application enabled-plugins 2>/dev/null || echo "[]")"
  new="$(python3 -c 'import ast,sys
s=sys.argv[1].replace("@as","").strip()
try:
    v=ast.literal_eval(s)
    if not isinstance(v,(list,tuple)): v=[]
except Exception:
    v=[]
v=[str(x) for x in v if str(x).lower() not in ("gspell","mousepad-plugin-gspell")]
print("[" + ",".join(repr(x) for x in v) + "]")' "$cur" 2>/dev/null || echo "[]")"
  gsettings set org.xfce.mousepad.state.application enabled-plugins "$new" >/dev/null 2>&1 || true
fi

# GNOME Text Editor / gedit-like schemas (only if present on this system)
gset org.gnome.TextEditor spellcheck false
gset org.gnome.gedit.preferences.editor spellcheck false

# Geany (config file, no gsettings) - only touch if config exists
for f in "${XDG_CONFIG_HOME:-$HOME/.config}/geany/geany.conf"; do
  [ -f "$f" ] || continue
  if grep -q '^pref_editor_spell_check=' "$f"; then
    sed -i 's/^pref_editor_spell_check=.*/pref_editor_spell_check=false/' "$f"
  fi
done

echo "[✓] Spellcheck disabled where supported (app-specific GTK/desktop apps)"
