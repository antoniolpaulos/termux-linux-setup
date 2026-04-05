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

main() {
    parse_args "$@"
    init_state_dir
    log "Test log entry"
    info "Info message"
    warn "Warning message"
    fail "Failure message"
    TOTAL_MODULES=5
    update_progress
    update_progress
    echo "Log written to: $LOG_FILE"
}

main "$@"
