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
    run_modules
}

main "$@"
