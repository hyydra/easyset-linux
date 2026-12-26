# Windows-style Ctrl+C / Ctrl+V

Copy and paste with plain **Ctrl+C / Ctrl+V** everywhere, never Shift+Ctrl, just like Windows.

- GUI apps (browser, editor, file manager, office) already behave this way on Linux.
- Terminals are the exception: there Ctrl+C means "interrupt", so copy/paste is Ctrl+Shift+C/V.
- This module switches the default terminal to **kitty** and configures it like Windows Terminal:
  - text selected + **Ctrl+C** -> copies (and clears the selection)
  - nothing selected + **Ctrl+C** -> interrupts the running program (also over ssh)
  - **Ctrl+V** -> pastes
- The terminal built into VS Code-family editors (VS Code, Insiders, VSCodium, Cursor, Antigravity; native and Flatpak) gets the same keys, via a marked block in each editor's `keybindings.json` (your own bindings and comments are kept; a backup is saved as `keybindings.json.easylinux-bak`).

```bash
./install.sh     # installs kitty if missing (sudo), writes config, sets it as XFCE default terminal (Ctrl+Alt+T)
./uninstall.sh   # removes the config, restores the previous default terminal
```
Other terminal apps (xfce4-terminal, Ptyxis, GNOME Terminal, xterm) are hidden from the menus, so kitty is the only terminal you meet; they stay installed, and `uninstall.sh` lists them again. Ctrl+Alt+T and "Open Terminal Here" open kitty.
