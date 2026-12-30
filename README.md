# easyset linux (easylinux)

A curated collection of automated fixers, watchdogs, and desktop utilities for Linux.

> ## ⚠️ Experimental and risky
> easylinux is experimental software. It changes system files (`/etc`, initramfs, the GRUB configuration), installs packages and runs as root. A mistake can leave a machine unable to boot or without a working desktop. It was written and tested on one machine (ThinkPad X280, Ubuntu, XFCE, GRUB, systemd); other distros, init systems and bootloaders are untested. The safety net (snapshots, GRUB guard, boot guard, `easyset --rollback`) lowers the risk but **does not remove it**; it cannot help if the kernel or bootloader itself fails to start. Read the scripts before running them, keep a live USB at hand, back up your data, and do not use it on a machine you cannot afford to repair. No warranty.

## The idea

Take a fresh Linux install and make it behave the way you expect, in one command, on any machine: Windows-style `Ctrl+C` / `Ctrl+V` everywhere (never Shift+Ctrl), one global keyboard layout, a desktop panel that restarts itself, working hardware (touchpad, TrackPoint, sleep/resume). Every change is **safe to try**: system files are snapshotted first, GRUB is hardened so you never get stuck at the boot menu, and a boot guard rolls everything back by itself if the machine stops reaching the desktop. Scripts are idempotent, detect the system they run on (distro, init, bootloader, desktop, hardware) and skip what does not apply, and say clearly what they did and what they skipped.

**Principles**
1. Never leave the machine unbootable: snapshot, rollback, GRUB guard, boot guard.
2. Detect, don't assume: no hard-wired distro, init or desktop where it can be avoided.
3. Idempotent and reversible: run twice, same result; every module can be undone.
4. Honest output: what was changed, what was skipped, what was not tested.
5. Verified sources only: packages come from the distribution's official, signed archive (or Lenovo's firmware via LVFS); no third-party snaps, PPAs or downloads.

## Supported systems

| System | State |
| --- | --- |
| Ubuntu (and derivatives such as Mint) with XFCE, GRUB, systemd | **Supported.** Developed and used daily on a ThinkPad X280 (Ubuntu 26.04). |
| Debian with XFCE, GRUB, systemd | **Expected to work**, tested only by the sandboxed tests in CI (Debian stable and testing). |
| Other distributions (Fedora, Arch, ...), other boot loaders (systemd-boot), other init systems | **Untested.** The system modules skip what they do not recognise; use `easyset --dry-run --all` first. |
| Wayland sessions | **Untested.** Several desktop modules assume X11. |
| Hardware | Model-specific fixes exist for the **ThinkPad X280** only and run only there. Everything else is detected by capability (for example the charge limit needs the `charge_control_*` thresholds) and skipped when missing. |

The CI runs the sandboxed tests inside Ubuntu 24.04, Ubuntu rolling, Debian stable and Debian testing (advisory legs). That checks the scripts, not real hardware: nothing here replaces trying it on the machine, so read `easyset --doctor` and the `--dry-run` output first. Working on your laptop? Open a [hardware report](https://github.com/hyydra/easyset-linux/issues/new?template=hardware-report.md) with the `easyset --doctor` output so it can be listed here. Machines are matched in `hardware/profiles.tsv` (DMI field, regular expression, status `verified`, `reported` or `untested`): a new model is one row, not new code.

## XFCE is the base

easyset linux is built on top of **XFCE**: the look (theme, icons, panel, desktop layout) and the settings are XFCE-based, and the hardware and safety layers work on any Linux. On a machine without XFCE, `sudo easyset --xfce` installs it from the distribution's official archive (also part of `--system`), then `easyset --user` applies the look. `easyset --doctor` shows what a machine has before anything is changed. Hardware/system modules detect the machine and skip what does not apply.

## Modules

### 1. Desktop Tweaks (`desktop/`)

#### XFCE Panel Watchdog (`desktop/xfce-panel-watchdog`)
- Automatically monitors and recovers `xfce4-panel` if it crashes or terminates.
- Re-attaches to the active user X11 session and session manager.
- Runs as a `systemd --user` service with crash-loop throttling.

#### XFCE Global Keyboard Layout (`desktop/xfce-global-keyboard`)
- Prevents language/layout resets between different application windows.
- Left Shift + left Alt switches to the next layout, and the panel indicator follows at once (`layout-shortcut.sh`, undo with `--undo`). The right Alt stays AltGr. A switching key you already set is kept. Shortcuts that contain Shift+Alt, such as Shift+Alt+Tab, switch the layout as well.
- Enforces a single global layout policy across the entire desktop.
- The panel's layout indicator shows the language in capitals in the normal panel font (`HU`, `US`) instead of a flag: the stock xkb plugin hard-codes a bold monospace font and lowercase codes, so it is replaced by a Generic Monitor (genmon) plugin running `easylinux-layout`. Clicking it switches to the next layout. A panel without the xkb plugin gets the indicator next to the tray when more than one layout is set (Settings > Keyboard > Layout). Undo: `desktop/xfce-global-keyboard/layout-indicator.sh --undo`.
- Hides IBus's redundant "EN" tray icon when IBus has no real input method (only plain keyboard engines): its menu opens in the top-left corner of the screen instead of by the icon, where it goes unnoticed and grabs the keyboard, so Print Screen and other shortcuts stop working until you click elsewhere. IBus itself keeps running; bring the icon back with `gsettings set org.freedesktop.ibus.panel show-icon-on-systray true`.
- IBus (the input-method framework for Chinese, Japanese, Korean, Indic input and the emoji picker) is not needed for typing Hungarian or other Latin layouts, which the XKB layouts handle. If you do not need it, `sudo apt remove ibus` is safe (it only drops the `ibus-table*` input tables); the module works with or without it.

#### Windows-style Clipboard (`desktop/windows-clipboard`)
- `Ctrl+C` / `Ctrl+V` copy and paste everywhere, including the terminal; never Shift+Ctrl.
- Uses the `kitty` terminal: selection + `Ctrl+C` copies, no selection + `Ctrl+C` still interrupts (also over ssh), like Windows Terminal.
- The terminal inside VS Code, VS Code Insiders, VSCodium, Cursor and Antigravity behaves the same way (keybindings added as a marked block; removed by `desktop/windows-clipboard/uninstall.sh`).

#### Yaru Theme (`desktop/theme`)
- One consistent look instead of Xubuntu's mix of Greybird (flat grey GTK) and the plain Default window frame, which made dialogs look unpolished: Yaru for GTK and window frames (sized by screen DPI), elementary icons (official `elementary-icon-theme` package; Yaru icons if it is not installed), Noto Sans as the UI font: `easyset --theme` (per user, no root; part of `--user`).
- **Light/dark cycle:** light from 07:00, dark from 19:00 (a `systemd --user` timer checks every 10 minutes and at login). Also sets the freedesktop colour-scheme hint, so GTK4, Chrome and Electron apps follow. Change the times in `~/.config/easylinux/theme.conf`.
- Why elementary and not Papirus: with Papirus, Ubuntu's `snapd-desktop-integration` keeps offering to install it as a snap for snap apps, and that snap comes from an unverified third-party publisher. elementary (like Yaru) is already provided to snaps by Canonical's `gtk-common-themes`, so nothing prompts.
- `easylinux-theme light|dark|toggle` picks one by hand and keeps it; `easylinux-theme auto` goes back to the schedule.
- The timers behind it (per-user systemd units in `~/.config/systemd/user`) work on the Easyset session's own settings and stay idle in the plain Xfce session.
- **Panel look** (`desktop/theme/panel-look.sh`, part of `--theme`): roomy 48 px bar with 32 px menu and task icons, 22 px status-tray icons and padded buttons (bigger click targets), a wide `Start` menu button (icon plus the word, easy to hit), a spacious start menu (screen-sized, no dark outline), no dotted drag-handle marks (position locked), flat "simplistic" weather icons, a battery icon next to the percentage instead of the bar, and modern Wi-Fi signal icons from the icon theme (`nm-applet --indicator` plus `nm-signal-icons.sh`). The show-desktop button is kept at the far right edge. `desktop/theme/panel-look.sh --undo` restores the previous values.
- **Taskbar items stay put** (`desktop/theme/panel-guard.py`, part of `--theme`): XFCE's own "Remove" (right-click on a panel item) no longer takes anything off for good, the item is back in about two seconds with its settings. Pinned apps go with "Unpin from taskbar" in the Start menu, open apps by closing them. Adding, moving and configuring items works as before. To remove something by hand: `systemctl --user stop easylinux-panel-guard`, remove it, then `systemctl --user start easylinux-panel-guard`.
- **Start menu (Win11-style)** (`desktop/theme/start-menu/`, part of `--theme`): a small Python3/GTK3 Start menu (no extra app descriptions): search, pinned app grid, recommended/recent grid, and power actions at the bottom (log out, sleep, restart and shut down ask for confirmation first). It installs a panel launcher next to the existing menu button and works on any XFCE panel layout (skips cleanly if XFCE/python3-gi is missing). Config: `~/.config/easylinux/start-menu.json` (`pinned`, `recent`).
- **Minimalist, colourless icon set** (`desktop/theme/minimal-icons.sh`, generated, part of `panel-look.sh`): flat grey battery icons (level bar, a bolt while charging; for xfce4-battery-plugin, upower and GTK status icons) and the desktop icons the theme provides (home, folder, file system, removable drive, trash). It is a small user icon theme `easylinux` that inherits elementary and adds only these icons. The panel's user-name menu button (log out / lock) is removed, since the Start menu has those buttons.
- **One window look** (`desktop/theme/make-xfwm4-theme.py`, built with the icons): a window frame theme `easylinux` / `easylinux-dark` (the Yaru frame with the same line glyphs as the icon set for minimize, maximize and close; close turns red on hover), the same button order everywhere (minimize, maximize, close on the right, in xfwm4 and in GTK headerbars) and `window-*-symbolic` line icons for apps that draw their own title bar.
- **Windows-like taskbar**: app buttons with their names on the left; tray, clock, battery and weather on the right; other background apps behind the tray arrow. Apps that ship their own logo keep it; folders, tray and status icons stay monochrome. Optional: `desktop/theme/docklike-taskbar.sh` swaps the list for icons only (no names) that you can right-click to pin, using the official `xfce4-docklike-plugin`; the running-app lines take your accent colour (`--undo` restores the list).
- **Desktop layout** (`desktop/theme/desktop-layout.sh`, part of `--theme`): desktop icons in columns at the far right edge, no "Arrange Icons: are you sure?" prompt, a single workspace and the same desktop on every workspace. `desktop-layout.sh --undo` restores the previous values.
- The previous values are saved once; `desktop/theme/uninstall.sh` restores them and removes the timer.

#### Keyboard Backlight Keys (`desktop/kbd-backlight`)
- XFCE does not bind `XF86KbdBrightnessUp/Down/LightOnOff`, so the backlight (Fn+Space on a ThinkPad) never turned on. Binds them to a small UPower helper (no root): `easyset --kbd-backlight`.
- Full brightness after power-on and after every wake-up (the firmware leaves it off): `sudo easyset --kbd-backlight-boot` (systemd services for boot and resume, as `systemd-backlight` restores the saved "off" state early at boot; also part of `--system`; skipped on machines without a keyboard backlight).
- Fn+Space cycles off / dim / bright; `easylinux-kbd-backlight up|down|cycle|on|off|status` works from a terminal too.

#### Suspend Keys (`desktop/suspend-keys`)
- On some machines xfce4-power-manager takes the suspend/power keys away from logind but does not act on them: logind logs `Suspend key pressed short.` and nothing sleeps (seen on the X280 with Fn+4). `easyset --suspend-keys` tells it to leave those keys to logind and to do nothing itself (otherwise one press suspends via logind and also pops up xfpm's own "hibernate?" dialog; per user) and sets `HandlePowerKey=suspend` / `HandleSuspendKey=suspend` in a logind drop-in (root; the default for the power button is power off). Part of `--user` / `--system`.
- Do not bind the keys to `systemctl suspend` as well: both would fire and the machine suspends twice.
- The short power-button press does reach logind on the X280 (`Power key pressed short.`), even though the kernel's `ff_pwr_btn` counter stays 0. Until `HandlePowerKey=suspend` is set, logind's default (power off) applies, so run the root part (`sudo easyset --suspend-keys`) before pressing the button.

#### Password Keyring (`desktop/keyring`)
- Installs GNOME Keyring, its PAM module, Seahorse and `secret-tool` so browsers, Wi-Fi, git and mail clients can store passwords and the keyring unlocks with the login: `sudo easyset --keyring` (also part of `--system`).
- Checks that the display manager's PAM stack loads `pam_gnome_keyring` and tells you if not. The `login` keyring needs the same password as the user account.

#### Windows-Style Update Manager (`desktop/windows-update`)
- Graphical update manager that asks before installing updates and before restarting (`windows-update-gui.py`).
- Never opens by itself: the tray icon shows when updates are waiting (see [Automatic updates](#automatic-updates)).
- Uses the administrator prompt (`pkexec`), never passwordless `sudo`. It never removes packages to update, and it cannot roll packages back.
- Installed via `easyset --windows-update` or from `desktop/windows-update/install.sh`.

#### Update notifications for easyset itself (`desktop/update`)
- Part of `easyset --user` (or `easyset --updater` alone): a daily user timer looks for a newer GitHub release and shows a notification, once per version.
- **The installed package updates itself** once a day (see [Automatic updates](#automatic-updates-apt-repo)); this check then only tells you when to log out and in. Without that (a git clone, or `AUTO_UPDATE=0`) it asks first: only *Update now* in the notification or `easylinux-update apply` does, through the signed apt repo (`pkexec apt-get install --only-upgrade easyset`) or, for a git clone, `git pull --ff-only` + `install.sh --user`.
- `easylinux-update status` shows the installed and the latest version. To turn the check off, put `{"check_easylinux_updates": false}` in `~/.config/easylinux/settings.json` (under `~/.easyset/config` in the Easyset session).

### 2. Hardware Tweaks (`hardware/`)

#### ThinkPad X280 System & Driver Fixes (`hardware/thinkpad-x280`)
- Fixes TrackPoint / clickpad conflicts (`synaptics_intertouch=0`).
- Touchpad resume reload hook after suspend.
- Fixes for udev power rules, obsolete ALSA ioctls, and crash dump cleanup.
- **Charging stops / charger not detected:** old Thunderbolt firmware (NVM 14.00). Fix: flash NVM 20.00 with `fwupd`. `easyset --tbt-check` warns about it (also at login); `sudo easyset --tbt-update` flashes it on request, never automatically. See [hardware/thinkpad-x280/README.md](hardware/thinkpad-x280/README.md#known-issue-charging-stops--charger-not-detected-thunderbolt-firmware).

- **Intel ME firmware update with a guarded reboot:** `easyset --me-check` (read-only) checks the charger, battery, UEFI boot, EFI partition, fwupd's UEFI updater, Secure Boot, the GRUB menu and unconfirmed easyset changes, and shows the version LVFS offers. `easyset --me-update` stages the update with fwupd (without fwupd's own reboot), checks that it is really waiting for the next boot and that Ubuntu stays first in the boot order, and reboots only after you type `REBOOT`. Run it again after the reboot to see the result. On request only. See [hardware/thinkpad-x280/README.md](hardware/thinkpad-x280/README.md#intel-me-firmware-update-guarded-reboot).

#### ThinkPad X280 Touchpad Full-Height Split (`hardware/thinkpad-x280`)
- Fixes `libinput` issue where mid/top clicks on the right side register as left clicks.
- Configures `synaptics` driver for a 50/50 vertical division across the full height of the pad (the split is computed from the pad's real coordinate range, e.g. X=3471 on the X280 PS/2 pad).
- Retains natural two-finger scrolling and tap-to-click.
- Flip the scroll direction any time: `easyset --scroll natural|traditional|toggle` (applies immediately, persists for the next login via the X config; undo with `easyset --rollback`).

### 3. Safety Net (`safety/`)
Distro-, init- and bootloader-independent. Every script that changes system files first runs `es_arm`, which detects the system (distro, init, bootloader, initramfs tool, kernels) and enables four layers. A layer that does not fit the system is skipped with a notice, never silently.

| Layer | What it does | Needs |
|---|---|---|
| 1. File snapshot | Copies every file it is about to change (plus the initramfs images) to `/var/backups/easylinux/<snapshot>/` and records files that did not exist | nothing (POSIX sh) |
| 2. FS snapshot | Creates a `snapper` snapshot; `ES_FS_SNAPSHOT=1` also does a `timeshift` one | snapper / timeshift |
| 3. GRUB guard | Makes sure the menu is visible, times out and **never waits forever** after a failed boot (Ubuntu's default `GRUB_RECORDFAIL_TIMEOUT=-1` leaves you stuck at GRUB; a hidden menu hides the older kernels). The new `grub.cfg` is generated to a temp file, validated with `grub-script-check`, and only then swapped in | GRUB (Debian/Ubuntu/Fedora/Arch/SUSE) |
| 4. Boot guard | If the next boot never reaches a desktop (or, on a headless box, a stable boot), the following boot rolls everything back before the display manager starts. A clean shutdown from a working desktop counts as healthy | systemd (OpenRC: best-effort, untested) |

**Undo**
- Normal system: `sudo easyset-rollback` (or `./install.sh --rollback`). `--list`, `--status`, or a specific snapshot dir are also accepted.
- GRUB menu: *Advanced options* -> an older kernel (its initramfs is never touched by easylinux) or *recovery mode* -> root shell, then `mount -o remount,rw / && easylinux-rollback`.
- Stuck at `grub rescue>`: `ls` to find the root partition, then `set root=(hd0,gpt2)`, `set prefix=(hd0,gpt2)/boot/grub`, `insmod normal`, `normal`. Once booted run `sudo update-grub` (or `easylinux-rollback`).
- Nothing boots: start a live USB, mount the root partition on `/mnt` (and `/boot`, `/boot/efi` if separate), then
  `sh /mnt/var/backups/easylinux/latest/rollback.sh --root /mnt`. Each snapshot carries its own copy of the rollback script.

**Limits (be honest)**
- If the kernel or the bootloader itself cannot start, no userspace guard can run. That is what layers 1-3, the older kernel and the live-USB path are for. Keep at least two kernels installed (`easylinux` warns if there is only one).
- Not rolled back: packages installed with the package manager (the snapshot prints a note with the removal command) and the user-level modules (the panel watchdog has `uninstall.sh`).
- NixOS / ostree systems regenerate `/etc`, so rollback is best-effort there.
- Tested here: Ubuntu + systemd + GRUB (file logic, GRUB hardening, guard logic, `--root`). Not tested on real Fedora/Arch/OpenRC/systemd-boot systems.

## Development

```bash
make test        # runs tests/run.sh: rollback, GRUB hardening, boot guard, modules, .deb build
```
The tests run fully sandboxed (temp dirs, stubbed `sudo`, fake `grub-mkconfig`); they never touch the real `/etc`, GRUB or packages. They also run on every push (GitHub Actions) and gate every release. What they cannot cover: real boots, real GRUB, real hardware, non-Ubuntu distros.

## Preview before you change anything

`easyset --dry-run --system` (also `--user` and `--all`) only lists the module steps it would run and changes nothing. `EASYLINUX_HARDWARE=thinkpad-x280` or `=generic` forces the hardware profile, to see what another machine would get. Both ideas come from [ubuntu-bootstrap](https://github.com/T-Green-hub/ubuntu-bootstrap), see [CREDITS.md](CREDITS.md).

## Battery charge limit (ThinkPad)

`easyset --charge-limit 80` stops charging at 80% (and starts again below 75%) to wear the battery less; `easyset --charge-limit status` shows the thresholds, `easyset --charge-limit off` removes the limit. The limit is applied again at every boot. It is opt-in and not part of `--system`. The idea comes from the charge limit setting of KDE Plasma and GNOME, see [CREDITS.md](CREDITS.md).

## Automatic updates

**Updates never open a window by themselves.** `easyset --user` stops Ubuntu's Update Manager from opening on its own and shows a tray icon only while updates or a restart are waiting (on Linux Mint, Mint's own icon, without its popups). Undo: `desktop/auto-updates/quiet-updates.sh --undo`.

`easyset --system` turns on background updates (`unattended-upgrades`) for the distribution's own archive only, and never reboots by itself. Where Linux Mint's automatic updates are already on, nothing is changed. To turn it off, set `AUTO_OS_UPDATES=0` in `/etc/easyset/easyset.conf` and delete `/etc/apt/apt.conf.d/51easylinux-distro-updates`.

`easyset --auto-updates` (opt-in, not part of `--system`) installs `unattended-upgrades` and lets it update the Ubuntu archive **and every third-party apt repository that is configured at that moment** (Chrome, Tailscale, vendor repositories such as Claude Desktop's), without ever rebooting by itself, and adds a daily timer that updates the user's Flatpak apps. Snaps already refresh themselves. Auto-updating a third-party repository is a trust decision, so re-run it after you add a new repository and remove `/etc/apt/apt.conf.d/51easylinux-auto-updates` to stop (`desktop/auto-updates/install.sh --undo` removes the Flatpak timer).

## Free icon set

The outline icons are also available on their own as **easyset linux** (CC0, public domain): `make icons` builds `dist/easyset-icons-<version>.tar.gz`, which every release ships. See [iconset/README.md](iconset/README.md).

## Administrator prompt instead of sudo

In a graphical session the installed package asks for the administrator password in a normal window (polkit, the Linux counterpart of Windows UAC) instead of `sudo` in a terminal. It is as safe as sudo: the password is still required, the dialog names the action ("easylinux wants to change system settings"), and the password is remembered for a few minutes, so a multi-step run asks once.
- The polkit action `org.easyset.apply` is bound to the installed, root-owned `easyset` command, which (through `--as-root`) runs nothing but the `*.sh` scripts shipped in its own install directory; path tricks (`..`, absolute paths) are refused.
- Single system commands that need root (installing kitty, staging the Intel ME update) use the same kind of window through plain `pkexec`. Cancelling it means no: nothing falls back to `sudo`.
- Scripts from a git checkout, and everything without a graphical session, use `sudo` as before (set `EASYLINUX_NO_POLKIT=1` to force it).
- Needs a polkit authentication agent in the session; XFCE/Xubuntu already runs one (`policykit-1-gnome`, `mate-polkit` or `lxpolkit`), and the package recommends one.

## Install as a package

```bash
make deb              # build dist/easyset_<version>_all.deb (needs dpkg-deb)
sudo apt install ./dist/easyset_*_all.deb
```
On install it applies the system settings (`easyset --system`: GRUB + rollback/boot guard + X280 on an X280), and applies the per-user settings once at each user's next login (keyboard, panel watchdog, Ctrl+C/Ctrl+V). Undo the system side anytime with `sudo easyset --rollback`. Edit `/etc/easyset/easyset.conf` to turn either off (`AUTO_SYSTEM` / `AUTO_USER`).

### Automatic updates (apt repo)

A signed apt repo is published to GitHub Pages on every release (`.github/workflows/apt-repo.yml`). **The package looks after itself:** installing it, also from a downloaded `.deb`, adds this repo and its key and starts `easyset-update.timer`, which installs a newer easyset once a day (only easyset, nothing else on the system; a failed try, for example right after sleep, is repeated a few minutes later). The system settings are applied right away with the safety net armed, the per-user ones at the next login; a notification says when to log out and in. This means that every published release reaches every machine without a question.

To turn it off, add `AUTO_UPDATE=0` to `/etc/easyset/easyset.conf` and run `sudo systemctl disable --now easyset-update.timer`. Removing the package removes the timer and the repo it added; a repo you added yourself is left alone. A version before 0.4.11 that was not installed from the repo needs one last update by hand (below). So may 0.4.11 to 0.4.14 on a computer that sleeps at night: their daily update could fail right after wake-up.

Add the repo (signed, once `public.key` is published):
```bash
curl -fsSL https://hyydra.github.io/easyset-linux/public.key | sudo gpg --dearmor -o /usr/share/keyrings/easyset.gpg
echo "deb [signed-by=/usr/share/keyrings/easyset.gpg] https://hyydra.github.io/easyset-linux stable main" | sudo tee /etc/apt/sources.list.d/easyset.list
sudo apt update && sudo apt install easyset
```

Before the signing key is set up (or for quick local testing), unsigned:
```bash
echo "deb [trusted=yes] https://hyydra.github.io/easyset-linux stable main" | sudo tee /etc/apt/sources.list.d/easyset.list
sudo apt update && sudo apt install easyset
```

Maintainer one-time setup: GitHub repo **Settings → Pages → Source: GitHub Actions**. For a signed repo add secrets `APT_SIGNING_KEY` (armored private key) and `APT_SIGNING_KEY_ID`; without them the repo is published unsigned (works with `[trusted=yes]`).

### Start from a clean XFCE
```bash
easyset --clean-xfce          # back up, then reset this user's XFCE settings (asks first)
easyset --user                # apply the easyset look and settings on top
easyset --clean-xfce --undo   # restore the backup, then log out and back in
```
This puts the panel, theme, shortcuts, wallpaper, window, power and default-app settings back to the distribution's defaults. Docks such as Plank no longer start. Display, keyboard and pointer settings, display scaling and other autostart entries are kept. Backups are in `~/.local/state/easylinux/xfce-reset/`. It never runs by itself: not at install time, at login, or as part of `--all`. `--undo` restores XFCE settings only, not what `easyset --user` adds elsewhere, such as timers and GTK styles.

Installing the package applies the settings, with the safety net armed first:
- **At install time (root):** GRUB hardening + rollback tool + boot guard on every machine, and the ThinkPad X280 fixes only on an X280 (`easyset --system`).
- **At each user's next login (once per version):** global keyboard layout, panel watchdog, Windows-style Ctrl+C/V (`easyset --user`).
- `kitty` and `xserver-xorg-input-synaptics` are pulled in as recommended packages (the package manager does it; scripts never call `apt` from inside dpkg).
- Opt out in `/etc/easyset/easyset.conf` (`AUTO_SYSTEM=0`, `AUTO_USER=0`), then run `sudo easyset --system` / `easyset --user` yourself.
- Undo: `sudo easyset --rollback`.

> Note: `--all` runs the same guarded system + user flow (hardware/desktop checks, safety-net armed first). The interactive menu is for picking single modules.

Other distros: `sudo make install` (generic, `PREFIX=/usr/local` works too) or `make tarball`. Pushing a tag `vX.Y.Z` (matching `VERSION`) makes the GitHub workflow publish the `.deb` and tarball as a release.

## Quick Start (try it on another machine)

Works on XFCE desktops (Xubuntu / XFCE-based). From a git checkout (no package install needed):

```bash
git clone https://github.com/hyydra/easyset-linux.git
cd easyset-linux
chmod +x install.sh

./install.sh --doctor        # read-only: shows what applies on this machine
./install.sh --user          # per-user settings (no root): theme/panel/start menu/keyboard/clipboard
```

Notes:
- `--user` is safe to re-run. It applies only where XFCE/xfconf is present and skips what doesn't apply.
- To apply only the look (theme + panel + desktop layout + Win11-style Start menu): `./install.sh --theme`
- To install only the Win11-style Start menu: `./install.sh --start-menu`
- System/boot hardening + hardware fixes (makes system changes, needs sudo; read `--doctor` first): `sudo ./install.sh --system` (undo: `sudo ./install.sh --rollback`)
- Full guarded run (system then user): `./install.sh --all`
- The Start menu needs Python3 + GTK3 bindings (usually present on XFCE). If missing: `sudo apt install python3-gi gir1.2-gtk-3.0`
- After `--theme`/`--start-menu`, the panel/menu refreshes automatically; if anything looks stale, run `xfce4-panel -r` or log out/in.

You can run individual modules directly via command-line flags:
```bash
# Install only the panel watchdog
./install.sh --panel

# Enforce global keyboard layout (no per-window switching)
./install.sh --keyboard

# Windows-style Ctrl+C / Ctrl+V everywhere (installs and defaults to kitty)
./install.sh --clipboard

# Theme + panel + desktop layout + Start menu (per user, no root)
./install.sh --theme

# Win11-style Start menu only (per user, no root)
./install.sh --start-menu

# Apply ThinkPad hardware & driver fixes
./install.sh --thinkpad

# Apply ThinkPad full-height touchpad split
./install.sh --touchpad

# Apply everything (system hardening + fixes, then per-user settings)
./install.sh --all

# What the package does automatically
./install.sh --user      # per-user settings (no root)
./install.sh --system    # boot hardening everywhere + hardware fixes where they apply

# Undo the last system change (snapshot restore)
./install.sh --rollback
```

## License

easylinux is free software under the [GNU General Public License v3.0](LICENSE). Ideas and small files taken from other projects are listed in [CREDITS.md](CREDITS.md).
