# easyset linux icons

A free, minimalist icon theme: one stroke style (rounded caps, 24 px grid), no
colour, about 440 SVG icons: apps (terminal, files, browser, mail, editor, settings, ...),
places, devices, tray (Bluetooth, Wi-Fi levels, volume levels, notifications, updates), dialogs
and a battery set with charging bolts, including the symbolic names GTK and upower use.

**Every icon is a transparent PNG** in black and white variants (multiple sizes), and also
ships as SVG (scalable). Light mode uses the dark icons; dark mode uses the white icons.

**License: CC0 (public domain).** Use, change and redistribute freely.

## Contents

- `scalable/` – SVG icons (icon theme)
- `png/black/<size>/` – transparent black PNGs (16,22,24,32,48,64,128,256)
- `png/white/<size>/` – transparent white PNGs (16,22,24,32,48,64,128,256)

## Install

```bash
tar xzf easyset-icons-*.tar.gz -C ~/.local/share/icons/     # or /usr/share/icons (root)
gtk-update-icon-cache -f -t ~/.local/share/icons/easyset
```
Then choose **easyset linux** in your desktop's appearance settings (XFCE: Settings ->
Appearance -> Icons; GNOME: Tweaks). It inherits Adwaita, so any icon it does not draw comes from there.

## Build it yourself

```bash
python3 desktop/theme/make-icons.py OUTPUT_DIR --png      # SVGs + transparent black/white PNGs
make icons                                                   # builds dist/easyset-icons-<version>.tar.gz
```
Every icon is defined as a few SVG shapes in `desktop/theme/make-icons.py`; add or change one there.
