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
    echo "Termux Linux Setup v${VERSION}"
    echo "Force all: $FORCE_ALL"
    echo "Dry run: $DRY_RUN"
    echo "Force modules: ${FORCE_MODULES[*]:-none}"
    echo "Skip modules: ${SKIP_MODULES[*]:-none}"
}

main "$@"
