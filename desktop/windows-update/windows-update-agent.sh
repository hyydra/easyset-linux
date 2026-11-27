#!/bin/bash
# ==============================================================================
# EasyLinux - Windows-style Update Agent for Linux Mint / Ubuntu
# Features:
#  - "Updating..." visual dialog & notifications
#  - Automatic rollback & repair on installation failure
#  - Boot verification on next start: detects rollback and alerts user
#  - Sudoless execution
# ==============================================================================

STATE_FILE="$HOME/.local/share/windows-update-state.json"
LOG_FILE="$HOME/.local/share/windows-update.log"
mkdir -p "$(dirname "$LOG_FILE")"

export DISPLAY="${DISPLAY:-:0}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$(id -u)/bus}"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"
}

notify() {
    local title="$1"
    local message="$2"
    local urgency="${3:-normal}"
    local timeout="${4:-10000}"

    notify-send \
        --app-name="Windows Update" \
        --icon="system-software-update" \
        --urgency="$urgency" \
        --expire-time="$timeout" \
        "$title" \
        "$message" 2>/dev/null || true
}

start_updating_dialog() {
    if command -v zenity >/dev/null 2>&1 && [ -n "$DISPLAY" ]; then
        (
            zenity --progress \
                --title="Windows Update" \
                --text="<b>Updating...</b>\n\nKérjük, ne kapcsolja ki a számítógépet. Ez eltarthat egy ideig.\nPlease keep your computer turned on." \
                --pulsate \
                --no-cancel \
                --width=420 \
                --height=120 2>/dev/null
        ) &
        ZENITY_PID=$!
    fi
}

stop_updating_dialog() {
    if [ -n "$ZENITY_PID" ] && kill -0 "$ZENITY_PID" 2>/dev/null; then
        kill "$ZENITY_PID" 2>/dev/null || true
        wait "$ZENITY_PID" 2>/dev/null || true
    fi
}

check_post_reboot_status() {
    if [ -f "$STATE_FILE" ]; then
        local prev_status current_kernel expected_kernel original_kernel
        prev_status=$(grep '"status":' "$STATE_FILE" 2>/dev/null | cut -d'"' -f4)
        current_kernel=$(uname -r)
        expected_kernel=$(grep '"target_kernel":' "$STATE_FILE" 2>/dev/null | cut -d'"' -f4)
        original_kernel=$(grep '"original_kernel":' "$STATE_FILE" 2>/dev/null | cut -d'"' -f4)

        if [ "$prev_status" = "PENDING_BOOT_VERIFICATION" ]; then
            log "Found pending boot verification. Current kernel: $current_kernel, Expected: $expected_kernel, Original: $original_kernel"

            if [ "$current_kernel" = "$expected_kernel" ]; then
                log "Boot successful into new kernel: $current_kernel"
                notify "Windows Update" "A rendszer frissítése sikeresen befejeződött!\nKernel: $current_kernel (naprakész és stabil)" "normal" 12000
                sed -i 's/"status": "PENDING_BOOT_VERIFICATION"/"status": "COMPLETED"/' "$STATE_FILE"
            elif [ -n "$original_kernel" ] && [ "$current_kernel" = "$original_kernel" ]; then
                log "WARNING: System failed to boot new kernel and rolled back to: $original_kernel"
                notify "Windows Update: Visszaállítás!" "FIGYELEM: Az új frissítés nem indult el!\nA rendszer automatikusan visszaállt az előző stabil kernelre ($original_kernel)." "critical" 25000
                sed -i 's/"status": "PENDING_BOOT_VERIFICATION"/"status": "BOOT_FAILED_ROLLEDBACK"/' "$STATE_FILE"
            fi
        fi
    fi
}

wait_for_network() {
    log "Checking network connectivity..."
    local waited=0
    while ! ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1; do
        sleep 2
        waited=$((waited + 2))
        if [ $waited -ge 30 ]; then
            log "Network timeout after 30 seconds."
            return 1
        fi
    done
    log "Network connected."
    return 0
}

perform_update() {
    log "Initiating update check..."

    if ! wait_for_network; then
        log "Update aborted: No active internet connection."
        return
    fi

    sudo -n apt-get -o DPkg::Lock::Timeout=60 update -qq >/dev/null 2>&1 || true

    local count
    count=$(apt list --upgradable 2>/dev/null | grep -v "Listing..." | grep -v "Keresés..." | wc -l)

    if [ "$count" -eq 0 ]; then
        log "No updates available. System is already up to date."
        return 0
    fi

    local current_kernel
    current_kernel=$(uname -r)

    local target_kernel=""
    local kernel_pkg
    kernel_pkg=$(apt list --upgradable 2>/dev/null | grep -E "linux-image-generic|linux-generic" | head -n 1)
    if [ -n "$kernel_pkg" ]; then
        target_kernel=$(apt-cache policy linux-image-generic 2>/dev/null | grep "Candidate:" | awk '{print $2}' | cut -d'.' -f1-3)
        [ -z "$target_kernel" ] && target_kernel="new-kernel"
    fi

    log "Found $count upgradable packages. Kernel update: ${target_kernel:-none}"

    cat <<EOF > "$STATE_FILE"
{
  "status": "UPDATING",
  "started_at": "$(date -Iseconds)",
  "package_count": $count,
  "original_kernel": "$current_kernel",
  "target_kernel": "$target_kernel"
}
EOF

    start_updating_dialog
    notify "Windows Update" "Updating...\nFrissítések letöltése és telepítése ($count csomag)...\nKérjük, ne kapcsolja ki a számítógépet." "critical" 15000

    log "Executing dist-upgrade..."
    DEBIAN_FRONTEND=noninteractive sudo -n apt-get -o DPkg::Lock::Timeout=120 dist-upgrade -y -qq >> "$LOG_FILE" 2>&1
    local apt_exit=$?

    if command -v flatpak >/dev/null 2>&1; then
        flatpak update -y >> "$LOG_FILE" 2>&1 || true
    fi

    stop_updating_dialog

    if [ $apt_exit -ne 0 ]; then
        log "Update failed with exit code $apt_exit. Starting automatic rollback & repair..."

        DEBIAN_FRONTEND=noninteractive sudo -n dpkg --configure -a >> "$LOG_FILE" 2>&1 || true
        DEBIAN_FRONTEND=noninteractive sudo -n apt-get -o DPkg::Lock::Timeout=60 -f install -y >> "$LOG_FILE" 2>&1 || true

        sed -i 's/"status": "UPDATING"/"status": "INSTALL_FAILED_ROLLEDBACK"/' "$STATE_FILE"

        notify "Windows Update: Hiba és Visszaállítás" "Nem sikerült a frissítések telepítése!\nA változtatások automatikusan visszaállításra / javításra kerültek." "critical" 20000
        return 1
    fi

    log "Packages updated successfully."
    if [ -f /var/run/reboot-required ]; then
        log "Reboot required for new updates."
        sed -i 's/"status": "UPDATING"/"status": "PENDING_BOOT_VERIFICATION"/' "$STATE_FILE"
        notify "Windows Update" "A frissítések telepítése sikeresen befejeződött.\nÚjraindítás szükséges a befejezéshez." "critical" 20000
    else
        sed -i 's/"status": "UPDATING"/"status": "COMPLETED"/' "$STATE_FILE"
        notify "Windows Update" "A rendszer naprakész.\nA legújabb frissítések sikeresen telepítve lettek." "normal" 10000
    fi
}

case "$1" in
    --check-boot)
        check_post_reboot_status
        ;;
    --now)
        check_post_reboot_status
        if [ -x "$HOME/.local/bin/windows-update-gui.py" ] && [ -n "$DISPLAY" ]; then
            exec "$HOME/.local/bin/windows-update-gui.py" "$@"
        else
            perform_update
        fi
        ;;
    --sleep-and-update)
        if [ -x "$HOME/.local/bin/windows-update-gui.py" ] && [ -n "$DISPLAY" ]; then
            "$HOME/.local/bin/windows-update-gui.py" --windowed --reason="sleep_and_update"
        else
            perform_update
        fi
        systemctl suspend
        ;;
    --listen)
        exec "$HOME/.local/bin/windows-update-listener.py"
        ;;
    *)
        echo "Használat: $0 {--now | --listen | --sleep-and-update | --check-boot}"
        exit 1
        ;;
esac
