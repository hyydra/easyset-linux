# Credits

easylinux is its own code, licensed under the GPL-3.0 (see [LICENSE](LICENSE)). Where an idea or a small file came from another project, it is listed here.

| What | Where it is used | Source | License |
| --- | --- | --- | --- |
| Dry-run mode (preview what would run, change nothing) | `install.sh --dry-run`, `EASYLINUX_DRY_RUN` | idea from [T-Green-hub/ubuntu-bootstrap](https://github.com/T-Green-hub/ubuntu-bootstrap) (`DRY_RUN=1`) | MIT |
| Forcing a hardware profile to preview or test on another machine | `EASYLINUX_HARDWARE` in `install.sh` | idea from [T-Green-hub/ubuntu-bootstrap](https://github.com/T-Green-hub/ubuntu-bootstrap) (`HARDWARE_PROFILE`) | MIT |
| ShellCheck settings | `.shellcheckrc` | adapted from the `.shellcheckrc` of [T-Green-hub/ubuntu-bootstrap](https://github.com/T-Green-hub/ubuntu-bootstrap) | MIT |
| Battery charge limit (stop charging at 80%) | `easyset --charge-limit`, `hardware/thinkpad-x280/set-charge-limit.sh` | idea from the charge limit setting of KDE Plasma and GNOME; code written from scratch | n/a (idea only) |

Ideas noted but not taken over yet:

- Quick settings panel (Wi-Fi, Bluetooth, brightness, power mode, do not disturb), as in GNOME and Windows 11.
- Saving and restoring the panel layout as an `xfce4-panel-profiles` file, as in the [Windows 11 style xfce4-panel theme](https://forum.zorin.com/t/a-custom-windows-11-xfce4-panel-theme-with-dark-and-light-themes/51780) shared on the Zorin forum.
- A generated `restore.sh` per layer next to the snapshot, as described in the [Ubuntu workstation setup series](https://dev.to/hippo0913/ubuntu-workstation-setup-series-index-3h0d).
