#!/usr/bin/env python3
"""Windows-style Ctrl+C / Ctrl+V in the terminal built into VS Code-family editors.

On Linux the integrated terminal of VS Code (and Insiders, VSCodium, Cursor,
Antigravity) copies with Ctrl+Shift+C. These keybindings make it behave like
kitty / Windows Terminal: Ctrl+C copies when text is selected and otherwise
still interrupts; Ctrl+V pastes.

keybindings.json is JSONC (comments allowed), so the user's file is never
re-serialised: a marked block is inserted right after the opening '[' and
removed again by --remove. Usage: vscode-terminal.py --add | --remove
"""
import json
import os
import re
import shutil
import sys

BEGIN = "// easylinux: Windows-style clipboard in the terminal (begin)"
END = "// easylinux: Windows-style clipboard in the terminal (end)"
BINDINGS = [
    {"key": "ctrl+c", "command": "workbench.action.terminal.copySelection",
     "when": "terminalFocus && terminalTextSelected"},
    {"key": "ctrl+v", "command": "workbench.action.terminal.paste",
     "when": "terminalFocus"},
]
# Config folders of the VS Code family (native and Flatpak); only existing ones are touched.
EDITORS = [
    ("VS Code", "{cfg}/Code"),
    ("VS Code Insiders", "{cfg}/Code - Insiders"),
    ("VSCodium", "{cfg}/VSCodium"),
    ("Cursor", "{cfg}/Cursor"),
    ("Antigravity", "{cfg}/Antigravity"),
    ("VS Code (Flatpak)", "{home}/.var/app/com.visualstudio.code/config/Code"),
    ("VSCodium (Flatpak)", "{home}/.var/app/com.vscodium.codium/config/VSCodium"),
]


def strip_jsonc(text):
    """Drop comments and trailing commas (outside strings) so json can parse it."""
    out, i, n, in_str = [], 0, len(text), False
    while i < n:
        c = text[i]
        if in_str:
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(text[i + 1]); i += 1
            elif c == '"':
                in_str = False
        elif c == '"':
            in_str = True; out.append(c)
        elif text.startswith("//", i):
            while i < n and text[i] != "\n":
                i += 1
            continue
        elif text.startswith("/*", i):
            j = text.find("*/", i + 2)
            i = n if j < 0 else j + 2
            continue
        else:
            out.append(c)
        i += 1
    return re.sub(r",(\s*[\]}])", r"\1", "".join(out))


def remove_block(text):
    return re.sub(r"[ \t]*" + re.escape(BEGIN) + r".*?" + re.escape(END) + r"[ \t]*\n?",
                  "", text, flags=re.S)


def add_block(text):
    if not strip_jsonc(text).strip():
        text = "[\n]\n"
    data = json.loads(strip_jsonc(text))          # raises on a broken file: we then skip it
    if not isinstance(data, list):
        raise ValueError("keybindings.json is not a list")
    start = strip_jsonc_index_of_array(text)
    rest_empty = not strip_jsonc(text[start + 1:]).strip().rstrip("]").strip()
    lines = [BEGIN]
    for k, b in enumerate(BINDINGS):
        last = k == len(BINDINGS) - 1
        lines.append(json.dumps(b) + ("" if last and rest_empty else ","))
    lines.append(END)
    block = "\n" + "\n".join("    " + l for l in lines)
    return text[:start + 1] + block + text[start + 1:]


def strip_jsonc_index_of_array(text):
    """Position of the top-level '[' in the original text (skipping leading comments)."""
    i, n = 0, len(text)
    while i < n:
        if text.startswith("//", i):
            i = text.find("\n", i); i = n if i < 0 else i
        elif text.startswith("/*", i):
            j = text.find("*/", i + 2); i = n if j < 0 else j + 2
        elif text[i] == "[":
            return i
        else:
            i += 1
    raise ValueError("no '[' found")


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    if mode not in ("--add", "--remove"):
        print(__doc__.strip().splitlines()[-1]); return 2
    home = os.path.expanduser("~")
    cfg = os.environ.get("XDG_CONFIG_HOME") or os.path.join(home, ".config")
    found = False
    for name, tmpl in EDITORS:
        base = tmpl.format(cfg=cfg, home=home)
        if not os.path.isdir(base):
            continue
        found = True
        user = os.path.join(base, "User")
        path = os.path.join(user, "keybindings.json")
        text = open(path, encoding="utf-8").read() if os.path.exists(path) else ""
        clean = remove_block(text)
        if mode == "--remove":
            if clean != text:
                open(path, "w", encoding="utf-8").write(clean)
                print(f"[✓] {name}: terminal keybindings removed")
            continue
        try:
            new = add_block(clean)
        except (ValueError, json.JSONDecodeError) as e:
            print(f"[!] {name}: {path} could not be read ({e}); left unchanged")
            continue
        if new != text:
            os.makedirs(user, exist_ok=True)
            if os.path.exists(path) and not os.path.exists(path + ".easylinux-bak"):
                shutil.copy2(path, path + ".easylinux-bak")
            open(path, "w", encoding="utf-8").write(new)
        print(f"[✓] {name}: terminal Ctrl+C = copy-or-interrupt, Ctrl+V = paste")
    if not found and mode == "--add":
        print("[skip] No VS Code-family editor found")
    return 0


if __name__ == "__main__":
    sys.exit(main())
