# ThinkPad X280 Hardware & System Fixes

Automated scripts and configurations to address known hardware quirks and system errors on the Lenovo ThinkPad X280 under Ubuntu / Debian-based Linux distributions.

### Modules:

#### 1. System & Driver Fixes (`fix-system-errors.sh`)
1. **Touchpad & TrackPoint Buttons Bug**: Configures `synaptics_intertouch=0` in `/etc/modprobe.d/psmouse.conf` to prevent physical button dropouts caused by SMBus passthrough conflicts.
2. **Sleep / Resume Touchpad Recovery**: Adds a systemd sleep hook (`/etc/systemd/system-sleep/touchpad-reload.sh`) to automatically reload the PS/2 mouse driver after suspend.
3. **Udev Lenovo Charge Rule**: Adds a file existence check (`TEST`) to avoid initramfs boot warnings if `lenovo-charge-fix.sh` is missing.
4. **ALSA `snd` Boot Error**: Optional helper modules (`snd-ioctl32`, `snd-seq`) that cannot be loaded early in the boot no longer make the `snd` line in `alsa-base.conf` fail (`fix-alsa-snd.sh`).
5. **Crash Dumps & Failed Units**: Flushes stale `/var/crash` dumps and resets systemd failed units.
6. **Initramfs Update**: Automatically runs `update-initramfs -u` to apply driver options early at boot.

Usage:
```bash
sudo ./fix-system-errors.sh
```

#### 2. Touchpad Full-Height Left/Right Button Split (`setup-touchpad-split.sh`)
Solves the issue where `libinput` only treats the bottom 1 cm as button areas and registers mid/upper right-side clicks as left clicks.
- Installs `xserver-xorg-input-synaptics`.
- Configures a 50/50 vertical division across the full height of the pad: anywhere on the right half clicks as Right Mouse Button.
- Retains natural two-finger scrolling and tap-to-click.

Usage:
```bash
sudo ./setup-touchpad-split.sh
```

#### 3. Fingerprint Reader After Sleep (`setup-fingerprint-resume.sh`)
Only when the `python3-validity` driver (with `open-fprintd`) is already installed; easyset does not install it.
- **Measured (2026-12-27):** on wake-up the reader (`06cb:009a`) disconnects and returns as a new USB device. The driver opens it only when it starts, so its resume step failed with `No such device` after each of 12 wake-ups, and the reader stayed dead until the driver was restarted.
- **Fix:** a drop-in makes `open-fprintd-resume.service` restart the driver instead.

Usage:
```bash
sudo ./setup-fingerprint-resume.sh
```

## Known issue: charging stops / charger not detected (Thunderbolt firmware)

Charging stops now and then or entirely, with any charger and cable. The power-button LED blinks on plug-in; the OS does not see the charger, or sees it for 1-2 s and loses it again.

**Cause:** The X280 charges **only over USB-C**, and the power negotiation (USB-PD) runs through the Thunderbolt 3 controller. Its old firmware (**NVM 14.00** and earlier) is the known 2018 ThinkPad Thunderbolt bug (X280, T480, T480s, X1 Carbon 6, ...): it wears out its own flash and USB-C, including charging, starts failing. Lenovo's fix is **NVM 20.00**.

**Diagnose:**
```bash
cat /sys/bus/thunderbolt/devices/0-0/nvm_version   # 14.0 or lower = affected
cat /sys/class/power_supply/AC/online              # 0 although the charger is plugged in
ls /sys/class/typec/                               # no port*-partner = nothing negotiated
```

**Automatic check:** `easyset --tbt-check` (also part of `--system`, and at login with a desktop notification) warns when the firmware is older than NVM 20. It never flashes by itself; `sudo easyset --tbt-update` flashes it with fwupd, with fwupd's AC check left on.

**Fix (tested on this X280, 2026-11-28):** flash the Thunderbolt firmware from LVFS with `fwupd`. Only that device; the BIOS (1.59) and EC (1.15) were already current.
```bash
sudo apt install fwupd
fwupdmgr get-devices                      # note the "Thunderbolt host controller" Device ID
sudo fwupdmgr update <Device ID>          # 14.00 -> 20.00
```
`fwupd` refuses to flash without AC power ("Device requires AC power to be connected") and `--force` does not override that. If the charger is not detected at all, set `IgnorePower=true` under `[fwupd]` in `/etc/fwupd/fwupd.conf`, run `sudo systemctl restart fwupd`, flash, then **remove the setting again**. The Thunderbolt update is small (258 kB) and is written to the inactive flash bank, but flashing on battery is at your own risk; have at least ~30% charge.

**After flashing:** unplug and replug the charger. For a few minutes it may still connect and drop every ~4 s ("Not charging" for a second); then it settled and charged at ~39 W. If it does not settle: shut down completely, unplug for 30 s, plug in while off, or do an EC reset (pinhole on the bottom, 10 s, without charger).

**Not the cause (checked):** the Linux UCSI driver (`ucsi_acpi`). Unloading and reloading it and replugging made no difference, so do not blacklist it. The battery itself was healthy (84% of design capacity, 166 cycles).

## Charger flaps although the firmware is current: stuck USB-C PD state (measured 2026-12-11)

Not the firmware bug above: Thunderbolt NVM was already **20.0**. The same charger and cable that had worked all day started to "flap", and a reboot fixed it. Measured:
- `AC/online` flips 1/0 every 1.5-5 s; `BAT0/status` alternates "Discharging" / "Not charging"; the battery lost ~15 W (6.60 -> 6.43 Wh in 40 s) while "plugged in".
- While flapping: `/sys/class/typec/port1/power_operation_mode` is `3.0A` (plain Type-C current advertisement, no USB-PD contract), `port1-partner/supports_usb_power_delivery` is `no`, `ucsi-source-psy-*` only shows 5 V / 3 A (15 W, too little to run the laptop), `fwupdmgr get-devices` says "System power is too low".
- After a reboot, with the same charger and cable: `power_operation_mode=usb_power_delivery`, `supports_usb_power_delivery=yes`, charging at ~30 W, stable. So it was a stuck state in the EC / PD / UCSI path, **not** the charger, the cable or the port.
- Trigger (not proven, timing only): it began right after a long lid-closed suspend (hours). Three episodes on 2026-12-10/11; two cleared by reboot, one recovered by itself after ~47 min.

Ruled out: Thunderbolt firmware (20.0), `ucsi_acpi` / typec / thunderbolt errors in `journalctl -k` (none), `charge_control_*` thresholds (0/100), runtime PM of the controllers (defaults), `lenovo-charge-fix.sh` (last acted 2026-10-30; its udev rule only runs on `add`), tlp / power-profiles-daemon (not running).

**Workaround:** reboot, or shut down fully and unplug for 30 s, then plug in. If it ever persists across that, then suspect the charger, cable or port. **Try before rebooting** (root, safe: tested 2026-12-11 on a healthy charger, PD came back within 6 s and stayed stable for 20 samples, no kernel errors): rebind the UCSI device, then replug the cable.
```bash
cd /sys/bus/platform/drivers/ucsi_acpi && echo USBC000:00 | sudo tee unbind >/dev/null && sleep 3 && echo USBC000:00 | sudo tee bind >/dev/null
```
Not yet tried **during** a flap, so it is not known whether it clears the stuck state. If it does, the fault is in the UCSI/PD handshake and not in the EC; if only a reboot or full shutdown helps, it is in the EC or the Thunderbolt/PD controller firmware.

**Catch the next episode while it happens:** `hardware/thinkpad-x280/charger-watch.sh install` starts a read-only user service (no root). When the AC state flips 4+ times in 12 s it writes one snapshot to the journal (USB-C mode, PD support, battery, last kernel lines, last resume, recently started units): `journalctl --user -t x280-charger-watch`. Run the rebind above first, then reboot; the snapshot is the evidence for what the trigger was.

**Suspend fails with "Freezing user space processes failed":** a `find` stuck in D state on the rclone Google Drive FUSE mount blocks it (seen 2026-12-10 and 2026-12-11; Wi-Fi is already down while suspending). `sudo desktop/rclone-suspend/install.sh` adds a systemd-sleep hook that stops `rclone-gdrive.service` before sleep and starts it after. Whether the failed suspend also causes the charger state is not known.

Quick check (read-only, one line per second):
```bash
while sleep 1; do echo "$(date +%T) AC=$(cat /sys/class/power_supply/AC/online) $(cat /sys/class/power_supply/BAT0/status) $(cat /sys/class/typec/port1/power_operation_mode) pd=$(cat /sys/class/typec/port1-partner/supports_usb_power_delivery 2>/dev/null)"; done
```

## Intel ME firmware update (guarded reboot)

The Intel Management Engine update from LVFS is a UEFI capsule: fwupd stages it, and the firmware applies it during the next boot. On this X280 (2026-12-01) the GNOME/Ubuntu firmware app failed with "Invalid file format" for 184.65.3590 -> 184.96.4657, so the update is done with `fwupdmgr`, and the reboot is guarded.

```bash
easyset --me-check     # read-only: what is offered, and whether the machine is ready
easyset --me-update    # stage, verify, then reboot only after you type REBOOT
easyset --me-update    # again after the reboot: old and new version, fwupd history on failure
```

Run as your normal user; the root steps ask for your password in the polkit window (or with `sudo` when there is no graphical session). From a git checkout use `./install.sh --me-check` / `--me-update`.

**Before staging** (any `STOP` cancels, nothing is changed): ThinkPad X280, charger connected, battery at least 30%, booted in UEFI mode, EFI partition mounted with at least 32 MB free, no unconfirmed easyset changes (the boot guard must not mistake the firmware reboot for a failed boot), and an ME update offered by LVFS. Warnings only: Secure Boot without fwupd's signed UEFI updater (`sudo apt install fwupd-signed`), a hidden GRUB menu.

**Before rebooting:** fwupd must mark the ME as waiting for a reboot, or `efibootmgr` must show a `BootNext` entry; otherwise there is no reboot, since it would change nothing. The first `BootOrder` entry must still be Ubuntu, so the laptop comes back to Ubuntu afterwards (if not: F12 at the Lenovo logo, choose ubuntu).

**Not readable from Linux:** BIOS setup (F1) > Security > UEFI BIOS Update Option > *Windows UEFI Firmware Update* must be Enabled, or the firmware ignores the capsule.

**During the reboot:** the Lenovo logo with an update message; the screen may go black and the laptop may restart 2-3 times, up to ~10 minutes. Do not power off, close the lid or unplug the charger until the login screen appears.

