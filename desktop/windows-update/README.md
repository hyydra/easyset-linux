# Windows-Style Update Manager (`desktop/windows-update`)

A graphical updater for apt-based systems. It asks before it installs anything and before it restarts.

## How it works
- **After wake-up or lid open**, the listener looks at the package lists the system already has (no root, no download). If there are updates, it opens a window that asks, at most once a day. How fresh those lists are depends on the system's own daily refresh (`apt-daily.timer`). A manual check always refreshes them.
- **Root steps use the administrator prompt** (`pkexec`), once to check manually and once to install. There is no `sudo` fallback and no passwordless `sudo` rule is needed. If you added one for an older version, remove it.
- **Updates never remove packages** (`apt-get upgrade --with-new-pkgs`). Updates that need a removal are left for you to do by hand. Existing configuration files are kept.
- **Sleep and shutdown are blocked while packages are installed**, where `systemd-inhibit` works. The window cannot be closed during that time.
- **Restarting is always your choice.** There is no countdown. *Update and Sleep* suspends after a successful update, or if there is nothing to install, and leaves any restart for later.
- **After a restart**, the running kernel is compared with the kernel the update installed, if it installed one.
- Flatpak apps are updated after the packages. If there are no package updates, they are not checked.

## Limits
- **There is no rollback.** If an update fails, half-configured packages are finished (`dpkg --configure -a`) and the result is reported. Older package versions are not restored, and easyset snapshots do not cover packages.
- The tests use stand-ins for `apt`, `pkexec` and Flatpak. They do not cover real updates, real restarts or the window itself.

## Files
- `windows_update_core.py`: update logic, without any GUI code
- `windows-update-gui.py`: the GTK 3 window
- `windows-update-listener.py`: wake-up and lid listener (`windows-update-agent.service`)
- `windows-update-agent.sh`: command-line entry point

Needs `pkexec` with a polkit agent, `python3-gi`, `python3-dbus` and GTK 3 (`gir1.2-gtk-3.0`).
Log: `~/.local/share/windows-update.log`

## Usage
```bash
~/.local/bin/windows-update-agent.sh --now
```
