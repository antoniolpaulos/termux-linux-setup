#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

#######################################################
#  Termux Linux Setup
#
#  Idempotent, resumable, modular installer for a
#  GPU-accelerated XFCE desktop on Termux.
#  Target: Qualcomm/Adreno devices.
#######################################################

readonly VERSION="1.0.0"
readonly STATE_DIR="$HOME/.termux-linux-setup"
readonly STATE_FILE="$STATE_DIR/state"
readonly LOG_FILE="$STATE_DIR/setup.log"

# Colors
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly YELLOW='\033[1;33m'
readonly CYAN='\033[0;36m'
readonly WHITE='\033[1;37m'
readonly GRAY='\033[0;90m'
readonly NC='\033[0m'

# Module registry
MODULES=()
MODULES_DESC=()
TOTAL_MODULES=0
CURRENT_MODULE=0

# CLI state
FORCE_ALL=false
FORCE_MODULES=()
SKIP_MODULES=()
DRY_RUN=false

init_state_dir() {
    mkdir -p "$STATE_DIR"
    touch "$STATE_FILE"
    echo "" >> "$LOG_FILE"
    log "=========================================="
    log "Setup started — $(date)"
    log "=========================================="
}

log() {
    echo "[$(date '+%H:%M:%S')] $1" >> "$LOG_FILE"
}

info() {
    echo -e "  ${GREEN}[+]${NC} $1"
    log "[INFO] $1"
}

warn() {
    echo -e "  ${YELLOW}[!]${NC} $1"
    log "[WARN] $1"
}

fail() {
    echo -e "  ${RED}[-]${NC} $1"
    log "[FAIL] $1"
}

show_log_tail() {
    echo -e "  ${GRAY}--- Last 10 lines of log ---${NC}"
    tail -10 "$LOG_FILE" | while IFS= read -r line; do
        echo -e "  ${GRAY}${line}${NC}"
    done
    echo -e "  ${GRAY}Full log: ${LOG_FILE}${NC}"
}

spinner() {
    local pid=$1
    local message=$2
    local spin='-\|/'
    local i=0

    while kill -0 "$pid" 2>/dev/null; do
        i=$(( (i + 1) % 4 ))
        printf "\r  ${CYAN}[${spin:$i:1}]${NC} %s  " "$message"
        sleep 0.1
    done

    wait "$pid"
    local exit_code=$?

    if [[ $exit_code -eq 0 ]]; then
        printf "\r  ${GREEN}[+]${NC} %s\n" "$message"
    else
        printf "\r  ${RED}[-]${NC} %s ${RED}FAILED${NC}\n" "$message"
    fi

    return $exit_code
}

install_pkg() {
    local pkg="$1"
    local name="${2:-$pkg}"

    log "[INSTALL] $pkg"
    (DEBIAN_FRONTEND=noninteractive apt-get install -y \
        -o Dpkg::Options::="--force-confold" "$pkg" >> "$LOG_FILE" 2>&1) &
    spinner $! "Installing ${name}..."
}

update_progress() {
    CURRENT_MODULE=$((CURRENT_MODULE + 1))
    local percent=$((CURRENT_MODULE * 100 / TOTAL_MODULES))
    local filled=$((percent / 5))
    local empty=$((20 - filled))

    local bar="${GREEN}"
    for ((i = 0; i < filled; i++)); do bar+="*"; done
    bar+="${GRAY}"
    for ((i = 0; i < empty; i++)); do bar+="."; done
    bar+="${NC}"

    echo ""
    echo -e "${WHITE}------------------------------------------------------------${NC}"
    echo -e "  PROGRESS: Step ${CURRENT_MODULE}/${TOTAL_MODULES}  ${bar}  ${WHITE}${percent}%${NC}"
    echo -e "${WHITE}------------------------------------------------------------${NC}"
    echo ""
}

register_module() {
    local name="$1"
    local desc="$2"
    MODULES+=("$name")
    MODULES_DESC+=("$desc")
}

is_complete() {
    grep -qx "$1" "$STATE_FILE" 2>/dev/null
}

mark_complete() {
    echo "$1" >> "$STATE_FILE"
    log "[COMPLETE] Module: $1"
}

should_skip() {
    local name="$1"
    for skip in "${SKIP_MODULES[@]+"${SKIP_MODULES[@]}"}"; do
        [[ "$skip" == "$name" ]] && return 0
    done
    return 1
}

should_force() {
    local name="$1"
    [[ "$FORCE_ALL" == true ]] && return 0
    for force in "${FORCE_MODULES[@]+"${FORCE_MODULES[@]}"}"; do
        [[ "$force" == "$name" ]] && return 0
    done
    return 1
}

run_modules() {
    TOTAL_MODULES=${#MODULES[@]}
    CURRENT_MODULE=0
    local passed=0
    local failed=0
    local skipped=0

    for i in "${!MODULES[@]}"; do
        local name="${MODULES[$i]}"
        local desc="${MODULES_DESC[$i]}"

        update_progress
        echo -e "${CYAN}[Step ${CURRENT_MODULE}/${TOTAL_MODULES}]${NC} ${desc}"
        echo ""

        # Skip check
        if should_skip "$name"; then
            info "Skipped (--skip-module)"
            skipped=$((skipped + 1))
            continue
        fi

        # Dry run
        if [[ "$DRY_RUN" == true ]]; then
            info "Would run: $name"
            skipped=$((skipped + 1))
            continue
        fi

        # Already complete? (unless forced)
        if ! should_force "$name" && is_complete "$name"; then
            # Double-check with the module's own check function
            if "mod_${name//-/_}_check" 2>/dev/null; then
                info "Already complete — skipping"
                skipped=$((skipped + 1))
                continue
            else
                warn "State says complete but check failed — re-running"
            fi
        fi

        # Run check (skip if already installed and not forced)
        if ! should_force "$name" && "mod_${name//-/_}_check" 2>/dev/null; then
            info "Already installed — marking complete"
            mark_complete "$name"
            skipped=$((skipped + 1))
            continue
        fi

        # Run install
        log "[RUN] Module: $name"
        if "mod_${name//-/_}_install"; then
            # Run verify
            if "mod_${name//-/_}_verify"; then
                mark_complete "$name"
                info "Done"
                passed=$((passed + 1))
            else
                fail "Installed but verification failed"
                show_log_tail
                failed=$((failed + 1))
            fi
        else
            fail "Installation failed"
            show_log_tail
            failed=$((failed + 1))
        fi
    done

    # Summary
    echo ""
    echo -e "${WHITE}============================================================${NC}"
    echo -e "  ${GREEN}Passed: ${passed}${NC}  ${RED}Failed: ${failed}${NC}  ${GRAY}Skipped: ${skipped}${NC}"
    echo -e "${WHITE}============================================================${NC}"
    echo ""

    if [[ $failed -gt 0 ]]; then
        warn "Some modules failed. Re-run to retry, or check: $LOG_FILE"
        return 1
    fi
    return 0
}

# =============================================================
#  MODULE: system-update
# =============================================================
mod_system_update_check() {
    # Always run — system updates should not be skipped
    return 1
}

mod_system_update_install() {
    log "[system-update] Updating package lists"
    (DEBIAN_FRONTEND=noninteractive apt-get update -y >> "$LOG_FILE" 2>&1) &
    spinner $! "Updating package lists..."
    local rc1=$?

    log "[system-update] Upgrading packages"
    (DEBIAN_FRONTEND=noninteractive apt-get upgrade -y \
        -o Dpkg::Options::="--force-confold" >> "$LOG_FILE" 2>&1) &
    spinner $! "Upgrading installed packages..."
    local rc2=$?

    return $((rc1 + rc2))
}

mod_system_update_verify() {
    return 0
}

register_module "system-update" "Updating system packages"

# =============================================================
#  MODULE: repositories
# =============================================================
mod_repositories_check() {
    dpkg -s x11-repo &>/dev/null && dpkg -s tur-repo &>/dev/null
}

mod_repositories_install() {
    install_pkg "x11-repo" "X11 Repository"
    install_pkg "tur-repo" "TUR Repository"
}

mod_repositories_verify() {
    dpkg -s x11-repo &>/dev/null && dpkg -s tur-repo &>/dev/null
}

register_module "repositories" "Adding package repositories"

# =============================================================
#  MODULE: termux-x11
# =============================================================
mod_termux_x11_check() {
    command -v termux-x11 &>/dev/null && command -v xrandr &>/dev/null
}

mod_termux_x11_install() {
    install_pkg "termux-x11-nightly" "Termux-X11 Display Server"
    install_pkg "xorg-xrandr" "XRandR (Display Settings)"
}

mod_termux_x11_verify() {
    command -v termux-x11 &>/dev/null && command -v xrandr &>/dev/null
}

register_module "termux-x11" "Installing Termux-X11 display server"

# =============================================================
#  MODULE: xfce-desktop
# =============================================================
mod_xfce_desktop_check() {
    command -v xfce4-session &>/dev/null
}

mod_xfce_desktop_install() {
    install_pkg "xfce4" "XFCE4 Desktop"
    install_pkg "xfce4-terminal" "XFCE4 Terminal"
    install_pkg "xfce4-whiskermenu-plugin" "Whisker Menu"
    install_pkg "plank-reloaded" "Plank Dock"
    install_pkg "thunar" "Thunar File Manager"
    install_pkg "mousepad" "Mousepad Editor"
}

mod_xfce_desktop_verify() {
    command -v xfce4-session &>/dev/null && command -v thunar &>/dev/null
}

register_module "xfce-desktop" "Installing XFCE4 desktop environment"

# =============================================================
#  MODULE: gpu-drivers
# =============================================================
mod_gpu_drivers_check() {
    dpkg -s mesa-zink &>/dev/null && dpkg -s mesa-vulkan-icd-freedreno &>/dev/null
}

mod_gpu_drivers_install() {
    install_pkg "mesa-zink" "Mesa Zink (OpenGL over Vulkan)"
    install_pkg "mesa-vulkan-icd-freedreno" "Turnip Adreno GPU Driver"
    install_pkg "vulkan-loader-android" "Vulkan Loader"
}

mod_gpu_drivers_verify() {
    dpkg -s mesa-zink &>/dev/null && dpkg -s vulkan-loader-android &>/dev/null
}

register_module "gpu-drivers" "Installing GPU drivers (Turnip/Zink)"

# =============================================================
#  MODULE: audio
# =============================================================
mod_audio_check() {
    command -v pulseaudio &>/dev/null
}

mod_audio_install() {
    install_pkg "pulseaudio" "PulseAudio Sound Server"
}

mod_audio_verify() {
    command -v pulseaudio &>/dev/null
}

register_module "audio" "Installing PulseAudio audio support"

# =============================================================
#  MODULE: productivity
# =============================================================
mod_productivity_check() {
    command -v firefox &>/dev/null && command -v vlc &>/dev/null
}

mod_productivity_install() {
    install_pkg "firefox" "Firefox Browser"
    install_pkg "vlc" "VLC Media Player"
    install_pkg "git" "Git Version Control"
    install_pkg "wget" "Wget Downloader"
    install_pkg "curl" "cURL"
}

mod_productivity_verify() {
    command -v firefox &>/dev/null && command -v git &>/dev/null
}

register_module "productivity" "Installing productivity apps"

# =============================================================
#  MODULE: dev-tools
# =============================================================
mod_dev_tools_check() {
    command -v python3 &>/dev/null && command -v node &>/dev/null && command -v code-oss &>/dev/null
}

mod_dev_tools_install() {
    install_pkg "python" "Python 3"
    install_pkg "nodejs" "Node.js"
    install_pkg "code-oss" "VS Code (code-oss)"
}

mod_dev_tools_verify() {
    command -v python3 &>/dev/null && command -v node &>/dev/null
}

register_module "dev-tools" "Installing development tools"

# =============================================================
#  MODULE: wine
# =============================================================
mod_wine_check() {
    command -v wine &>/dev/null
}

mod_wine_install() {
    # Remove old wine to avoid conflicts
    log "[wine] Removing old wine-stable if present"
    (DEBIAN_FRONTEND=noninteractive apt-get remove -y wine-stable >> "$LOG_FILE" 2>&1) || true

    install_pkg "hangover-wine" "Wine (Hangover)"
    install_pkg "hangover-wowbox64" "Box64 Wrapper"

    # Symlink wine binaries into PATH
    local wine_bin="${PREFIX}/opt/hangover-wine/bin"
    if [[ -x "${wine_bin}/wine" ]]; then
        ln -sf "${wine_bin}/wine" "${PREFIX}/bin/wine"
        ln -sf "${wine_bin}/winecfg" "${PREFIX}/bin/winecfg"
        info "Wine symlinks created"
    else
        warn "Wine binary not found at ${wine_bin}/wine — skipping symlinks"
    fi

    # Font smoothing
    log "[wine] Applying font smoothing registry fix"
    wine reg add "HKEY_CURRENT_USER\\Control Panel\\Desktop" \
        /v FontSmoothing /t REG_SZ /d 2 /f >> "$LOG_FILE" 2>&1 || true
}

mod_wine_verify() {
    command -v wine &>/dev/null
}

register_module "wine" "Installing Wine/Hangover for Windows apps"

# =============================================================
#  MODULE: gpu-config
# =============================================================
mod_gpu_config_check() {
    [[ -f "$HOME/.config/termux-gpu.sh" ]]
}

mod_gpu_config_install() {
    mkdir -p "$HOME/.config"

    cat > "$HOME/.config/termux-gpu.sh" << 'GPUEOF'
# Termux Linux Setup — GPU Acceleration Config
export MESA_NO_ERROR=1
export MESA_GL_VERSION_OVERRIDE=4.6
export MESA_GLES_VERSION_OVERRIDE=3.2
export GALLIUM_DRIVER=zink
export MESA_LOADER_DRIVER_OVERRIDE=zink
export TU_DEBUG=noconform
export MESA_VK_WSI_PRESENT_MODE=immediate
export ZINK_DESCRIPTORS=lazy
GPUEOF

    info "GPU config written to ~/.config/termux-gpu.sh"

    # Source from .bashrc if not already there
    if ! grep -q "termux-gpu.sh" "$HOME/.bashrc" 2>/dev/null; then
        echo 'source "$HOME/.config/termux-gpu.sh" 2>/dev/null' >> "$HOME/.bashrc"
        info "Added GPU config to ~/.bashrc"
    fi
}

mod_gpu_config_verify() {
    [[ -f "$HOME/.config/termux-gpu.sh" ]] && grep -q "GALLIUM_DRIVER" "$HOME/.config/termux-gpu.sh"
}

register_module "gpu-config" "Writing GPU environment config"

# =============================================================
#  MODULE: launcher
# =============================================================
mod_launcher_check() {
    [[ -x "$HOME/start-linux.sh" ]] && [[ -x "$HOME/stop-linux.sh" ]]
}

mod_launcher_install() {
    # --- start-linux.sh ---
    cat > "$HOME/start-linux.sh" << 'STARTEOF'
#!/data/data/com.termux/files/usr/bin/bash
echo ""
echo "Starting Termux Linux Desktop..."
echo ""

# Load GPU config
source "$HOME/.config/termux-gpu.sh" 2>/dev/null

# Kill stale sessions
echo "[*] Cleaning up old sessions..."
pkill -9 -f "termux.x11" 2>/dev/null
pkill -9 -f "xfce4-session" 2>/dev/null
pkill -9 -f "dbus-daemon" 2>/dev/null

# Audio setup
unset PULSE_SERVER
pulseaudio --kill 2>/dev/null
sleep 0.5
echo "[*] Starting audio server..."
pulseaudio --start --exit-idle-time=-1
sleep 1
pactl load-module module-native-protocol-tcp \
    auth-ip-acl=127.0.0.1 auth-anonymous=1 2>/dev/null
export PULSE_SERVER=127.0.0.1

# Start X11 server
echo "[*] Starting X11 display server..."
termux-x11 :0 -ac &
sleep 3
export DISPLAY=:0

echo ""
echo "--------------------------------------------"
echo "  Open the Termux-X11 app to see desktop!"
echo "  Audio is enabled."
echo "--------------------------------------------"
echo ""

exec startxfce4
STARTEOF
    chmod +x "$HOME/start-linux.sh"
    info "Created ~/start-linux.sh"

    # --- stop-linux.sh ---
    cat > "$HOME/stop-linux.sh" << 'STOPEOF'
#!/data/data/com.termux/files/usr/bin/bash
echo "Stopping Termux Linux Desktop..."
pkill -9 -f "termux.x11" 2>/dev/null
pkill -9 -f "pulseaudio" 2>/dev/null
pkill -9 -f "xfce4-session" 2>/dev/null
pkill -9 -f "startxfce4" 2>/dev/null
pkill -9 -f "dbus-daemon" 2>/dev/null
echo "Desktop stopped."
STOPEOF
    chmod +x "$HOME/stop-linux.sh"
    info "Created ~/stop-linux.sh"

    # --- plank autostart ---
    mkdir -p "$HOME/.config/autostart"
    cat > "$HOME/.config/autostart/plank.desktop" << 'PLANKEOF'
[Desktop Entry]
Type=Application
Exec=plank
Hidden=false
NoDisplay=false
X-GNOME-Autostart-enabled=true
Name=Plank
PLANKEOF
    info "Plank dock set to autostart"
}

mod_launcher_verify() {
    [[ -x "$HOME/start-linux.sh" ]] && [[ -x "$HOME/stop-linux.sh" ]]
}

register_module "launcher" "Creating start/stop desktop scripts"

show_help() {
    cat << EOF
Termux Linux Setup v${VERSION}

Usage: $(basename "$0") [OPTIONS]

Options:
  --force                Re-run all modules from scratch
  --force-module <name>  Re-run a specific module (repeatable)
  --skip-module <name>   Skip a specific module (repeatable)
  --dry-run              Show what would run without doing anything
  --help                 Show this help message

Modules (in execution order):
  system-update    Update system packages
  repositories     Add x11-repo and tur-repo
  termux-x11       Install Termux-X11 display server
  xfce-desktop     Install XFCE4 desktop environment
  gpu-drivers      Install Mesa/Turnip GPU drivers
  audio            Install PulseAudio
  productivity     Install Firefox, VLC, git, wget, curl
  dev-tools        Install Python, Node.js, VS Code
  wine             Install Wine/Hangover for Windows apps
  gpu-config       Write GPU environment config
  launcher         Create start/stop desktop scripts

State: $STATE_DIR
Log:   $LOG_FILE
EOF
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --force)
                FORCE_ALL=true
                shift
                ;;
            --force-module)
                [[ -z "${2:-}" ]] && { echo "Error: --force-module requires a name"; exit 1; }
                FORCE_MODULES+=("$2")
                shift 2
                ;;
            --skip-module)
                [[ -z "${2:-}" ]] && { echo "Error: --skip-module requires a name"; exit 1; }
                SKIP_MODULES+=("$2")
                shift 2
                ;;
            --dry-run)
                DRY_RUN=true
                shift
                ;;
            --help|-h)
                show_help
                exit 0
                ;;
            *)
                echo "Unknown option: $1"
                echo "Run with --help for usage."
                exit 1
                ;;
        esac
    done
}

show_banner() {
    echo ""
    echo -e "${CYAN}    ┌──────────────────────────────────────────┐${NC}"
    echo -e "${CYAN}    │                                          │${NC}"
    echo -e "${CYAN}    │        Termux Linux Setup v${VERSION}         │${NC}"
    echo -e "${CYAN}    │                                          │${NC}"
    echo -e "${CYAN}    └──────────────────────────────────────────┘${NC}"
    echo ""
}

main() {
    parse_args "$@"
    init_state_dir

    show_banner

    echo -e "  Device setup for ${WHITE}Qualcomm/Adreno${NC} GPU acceleration"
    echo -e "  State: ${GRAY}${STATE_DIR}${NC}"
    echo -e "  Log:   ${GRAY}${LOG_FILE}${NC}"
    echo ""

    if [[ "$FORCE_ALL" == true ]]; then
        warn "Force mode: all modules will re-run"
        echo ""
    fi

    if [[ "$DRY_RUN" == true ]]; then
        warn "Dry run: no changes will be made"
        echo ""
    fi

    local rc=0
    run_modules || rc=$?

    if [[ $rc -eq 0 ]]; then
        echo -e "  ${GREEN}Setup complete!${NC}"
        echo ""
        echo -e "  Start your desktop:  ${WHITE}bash ~/start-linux.sh${NC}"
        echo -e "  Stop your desktop:   ${WHITE}bash ~/stop-linux.sh${NC}"
        echo ""
        echo -e "  ${GRAY}Then open the Termux-X11 app on your device.${NC}"
        echo ""
    fi

    return $rc
}

main "$@"
