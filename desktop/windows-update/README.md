# Windows-Style Update Manager (`desktop/windows-update`)

Automated Linux updater featuring an authentic Windows-style progress screen, automatic wake/lid-open checks, and sudoless background operation.

## Components

- **`windows-update-gui.py`**: Full-screen or windowed GTK3 interface rendering real-time progress and package updates.
- **`windows-update-listener.py`**: D-Bus event listener triggered on system resume and lid-open events.
- **`windows-update-agent.sh`**: APT update orchestrator with safe verification and auto-reboot support.
- **`windows-update-agent.service`**: Systemd user service managing background listeners.

## Usage

Manual test run in a window:
```bash
~/.local/bin/windows-update-gui.py --windowed
```
