#!/usr/bin/env bash

# ==============================================================================
# 🚀 Universal Script Installer & Package Manager
# Author: Raj & Contributors
# Supported OS: Ubuntu/Debian, Arch, Fedora/RHEL, Alpine, macOS, Windows (Git Bash/MSYS/WSL)
# ==============================================================================

VERSION="2.1.0"
DEFAULT_CONFIG_URL="https://raw.githubusercontent.com/raj5222/Script-Installer/main/config.json"
TMP_DIR="/tmp/script-installer-$$"
REG="$TMP_DIR/registry.tmp"
BACKUP_DIR="$TMP_DIR/backups"
SELECTED_OUT="$TMP_DIR/selected.tmp"

# --- System & OS Detection Engine ---
detect_system_info() {
    SYS_ARCH="$(uname -m 2>/dev/null || echo "unknown")"
    SYS_KERNEL="$(uname -r 2>/dev/null || echo "unknown")"
    local raw_os="$(uname -s 2>/dev/null || echo "Linux")"

    SYS_IS_WINDOWS=false
    SYS_IS_MACOS=false
    SYS_IS_WSL=false
    SYS_IS_LINUX=false
    SYS_IS_BSD=false

    case "$raw_os" in
        Darwin*)
            SYS_FAMILY="macOS"
            SYS_IS_MACOS=true
            local mac_prod
            mac_prod=$(sw_vers -productName 2>/dev/null || echo "macOS")
            local mac_ver
            mac_ver=$(sw_vers -productVersion 2>/dev/null || echo "")
            local mac_build
            mac_build=$(sw_vers -buildVersion 2>/dev/null || echo "")
            SYS_OS="$mac_prod"
            SYS_VERSION="${mac_ver}${mac_build:+ (Build $mac_build)}"
            SYS_DISTRO="macos"

            if [ -d "/opt/homebrew/bin" ]; then
                SYS_DEFAULT_BIN="/opt/homebrew/bin"
            else
                SYS_DEFAULT_BIN="/usr/local/bin"
            fi
            SYS_USER_BIN="$HOME/.local/bin"
            ;;
        MINGW*|MSYS*)
            SYS_FAMILY="Windows"
            SYS_IS_WINDOWS=true
            SYS_DISTRO="windows_mingw"
            SYS_OS="Windows (Git Bash/MSYS2)"
            SYS_VERSION="$(uname -r 2>/dev/null || echo "Windows NT")"
            SYS_DEFAULT_BIN="$HOME/bin"
            SYS_USER_BIN="$HOME/bin"
            ;;
        CYGWIN*)
            SYS_FAMILY="Windows"
            SYS_IS_WINDOWS=true
            SYS_DISTRO="windows_cygwin"
            SYS_OS="Windows (Cygwin)"
            SYS_VERSION="$(uname -r 2>/dev/null || echo "Windows NT")"
            SYS_DEFAULT_BIN="/usr/local/bin"
            SYS_USER_BIN="$HOME/bin"
            ;;
        Linux*)
            SYS_FAMILY="Linux"
            SYS_IS_LINUX=true

            if grep -qiE '(microsoft|wsl)' /proc/version 2>/dev/null || [ -n "${WSL_DISTRO_NAME:-}" ]; then
                SYS_IS_WSL=true
            fi

            if [ -f /etc/os-release ]; then
                SYS_OS="$(grep -E '^PRETTY_NAME=' /etc/os-release | cut -d= -f2- | tr -d '"')"
                [ -z "$SYS_OS" ] && SYS_OS="$(grep -E '^NAME=' /etc/os-release | cut -d= -f2- | tr -d '"')"
                SYS_VERSION="$(grep -E '^VERSION=' /etc/os-release | cut -d= -f2- | tr -d '"')"
                [ -z "$SYS_VERSION" ] && SYS_VERSION="$(grep -E '^VERSION_ID=' /etc/os-release | cut -d= -f2- | tr -d '"')"
                SYS_DISTRO="$(grep -E '^ID=' /etc/os-release | cut -d= -f2- | tr -d '"' | tr '[:upper:]' '[:lower:]')"
            elif [ -f /etc/redhat-release ]; then
                SYS_OS=$(cat /etc/redhat-release)
                SYS_DISTRO="rhel"
                SYS_VERSION=""
            elif [ -f /etc/debian_version ]; then
                SYS_OS="Debian $(cat /etc/debian_version)"
                SYS_DISTRO="debian"
                SYS_VERSION=$(cat /etc/debian_version)
            elif [ -f /etc/alpine-release ]; then
                SYS_OS="Alpine Linux $(cat /etc/alpine-release)"
                SYS_DISTRO="alpine"
                SYS_VERSION=$(cat /etc/alpine-release)
            else
                SYS_OS="Linux (Generic)"
                SYS_DISTRO="linux"
                SYS_VERSION=""
            fi

            if [ "$SYS_IS_WSL" = true ]; then
                SYS_OS="$SYS_OS (WSL${WSL_DISTRO_NAME:+: $WSL_DISTRO_NAME})"
            fi

            SYS_DEFAULT_BIN="/usr/local/bin"
            SYS_USER_BIN="$HOME/.local/bin"
            ;;
        *BSD*)
            SYS_FAMILY="BSD"
            SYS_IS_BSD=true
            SYS_OS="$raw_os"
            SYS_VERSION="$(uname -r 2>/dev/null || echo "")"
            SYS_DISTRO="bsd"
            SYS_DEFAULT_BIN="/usr/local/bin"
            SYS_USER_BIN="$HOME/.local/bin"
            ;;
        *)
            SYS_FAMILY="Unix"
            SYS_OS="$raw_os"
            SYS_VERSION="$(uname -r 2>/dev/null || echo "")"
            SYS_DISTRO="unknown"
            SYS_DEFAULT_BIN="/usr/local/bin"
            SYS_USER_BIN="$HOME/.local/bin"
            ;;
    esac

    if command -v apt-get >/dev/null 2>&1; then
        SYS_PM="apt"
    elif command -v pacman >/dev/null 2>&1; then
        SYS_PM="pacman"
    elif command -v dnf >/dev/null 2>&1; then
        SYS_PM="dnf"
    elif command -v yum >/dev/null 2>&1; then
        SYS_PM="yum"
    elif command -v zypper >/dev/null 2>&1; then
        SYS_PM="zypper"
    elif command -v apk >/dev/null 2>&1; then
        SYS_PM="apk"
    elif command -v xbps-install >/dev/null 2>&1; then
        SYS_PM="xbps"
    elif command -v eopkg >/dev/null 2>&1; then
        SYS_PM="eopkg"
    elif command -v brew >/dev/null 2>&1; then
        SYS_PM="brew"
    elif command -v port >/dev/null 2>&1; then
        SYS_PM="port"
    elif command -v nix-env >/dev/null 2>&1; then
        SYS_PM="nix"
    elif command -v pkg >/dev/null 2>&1; then
        SYS_PM="pkg"
    elif command -v pkg_add >/dev/null 2>&1; then
        SYS_PM="pkg_add"
    elif command -v pkgin >/dev/null 2>&1; then
        SYS_PM="pkgin"
    elif command -v winget.exe >/dev/null 2>&1 || command -v winget >/dev/null 2>&1; then
        SYS_PM="winget"
    elif command -v choco.exe >/dev/null 2>&1 || command -v choco >/dev/null 2>&1; then
        SYS_PM="choco"
    elif command -v scoop >/dev/null 2>&1; then
        SYS_PM="scoop"
    else
        SYS_PM="none"
    fi
}

detect_system_info

# --- Terminal Capabilities & Colors ---
setup_colors() {
    if [[ -t 1 ]] && [[ -z "${NO_COLOR:-}" ]] && [[ "$COLOR_OUTPUT" != "false" ]]; then
        C_RESET='\033[0m'
        C_BOLD='\033[1m'
        C_DIM='\033[2m'
        C_ITALIC='\033[3m'
        C_UNDERLINE='\033[4m'
        
        C_RED='\033[38;5;196m'
        C_GRN='\033[38;5;46m'
        C_YLW='\033[38;5;220m'
        C_BLU='\033[38;5;39m'
        C_MAG='\033[38;5;207m'
        C_CYN='\033[38;5;51m'
        C_WHT='\033[38;5;255m'
        C_GRY='\033[38;5;244m'
        C_DGRY='\033[38;5;238m'
        
        C_ACCENT='\033[38;5;45m'
        C_ACCENT2='\033[38;5;141m'
        BG_SEL='\033[48;5;236m'
    else
        C_RESET='' C_BOLD='' C_DIM='' C_ITALIC='' C_UNDERLINE=''
        C_RED='' C_GRN='' C_YLW='' C_BLU='' C_MAG='' C_CYN='' C_WHT='' C_GRY='' C_DGRY=''
        C_ACCENT='' C_ACCENT2='' BG_SEL=''
    fi

    # Symbols
    SYM_CHECK="${C_GRN}✔${C_RESET}"
    SYM_CROSS="${C_RED}✖${C_RESET}"
    SYM_INFO="${C_BLU}ℹ${C_RESET}"
    SYM_WARN="${C_YLW}⚠${C_RESET}"
    SYM_ARROW="${C_ACCENT}➜${C_RESET}"
    SYM_DOT="${C_CYN}●${C_RESET}"
}

COLOR_OUTPUT="true"
setup_colors

# --- Cleanup & Traps ---
cleanup() {
    local exit_code=$?
    tput cnorm 2>/dev/null || true
    stty echo 2>/dev/null || true
    rm -rf "$TMP_DIR" 2>/dev/null || true
    exit $exit_code
}

trap cleanup EXIT
trap 'echo -e "\n\n ${SYM_CROSS} ${C_RED}Aborted by user.${C_RESET}\033[K\n"; exit 130' INT TERM

# --- Global Flags & Settings ---
ACTION="install"
AUTO_ALL=false
UPDATE_ONLY=false
DRY_RUN=false
USER_MODE=false
VERBOSE=false
SHOW_LIST=false
SHOW_SYSTEM=false
SHOW_INFO=""
TARGET_PREFIX=""
CLI_TARGETS=()
CONFIG_SOURCE=""

# Ensure TTY for interactive UI even when piped via curl | bash
if [ -e /dev/tty ]; then
    TTY_DEV="/dev/tty"
elif [ -t 0 ]; then
    TTY_DEV="/dev/stdin"
else
    TTY_DEV=""
fi
TTY_IN="$TTY_DEV"

# --- Helper Functions ---
print_banner() {
    clear 2>/dev/null || true
    local mode_str="System"
    [ "$USER_MODE" = true ] && mode_str="User (~/.local/bin)"
    [ -n "$TARGET_PREFIX" ] && mode_str="Custom ($TARGET_PREFIX)"

    python3 -c "
import sys, re

def strip_ansi(text):
    return re.sub(r'\x1b\[[0-9;]*[a-zA-Z]', '', text)

def pad(text, width=72):
    vis = len(strip_ansi(text))
    return text + (' ' * max(0, width - vis))

w = 72
accent = '$C_ACCENT2'
reset = '$C_RESET'
bold = '$C_BOLD'
cyn = '$C_CYN'
dim = '$C_DIM'
gry = '$C_GRY'
wht = '$C_WHT'
mag = '$C_MAG'

l1 = '   ' + bold + cyn + '⚡ SCRIPT INSTALLER & TOOL MANAGER' + reset + ' ' + dim + 'v$VERSION' + reset
l2 = '   ' + gry + 'Cross-Platform Shell Utility & Package Distributor' + reset
l3 = '   ' + dim + 'OS:' + reset + ' ' + wht + '$SYS_OS' + reset + ' ' + dim + '($SYS_ARCH)' + reset + '  ' + dim + '• PM:' + reset + ' ' + cyn + '$SYS_PM' + reset + '  ' + dim + '• Mode:' + reset + ' ' + mag + '$mode_str' + reset

print(accent + '╭' + ('─' * w) + '╮' + reset)
print(accent + '│' + reset + pad(l1, w) + accent + '│' + reset)
print(accent + '│' + reset + pad(l2, w) + accent + '│' + reset)
print(accent + '│' + reset + pad(l3, w) + accent + '│' + reset)
print(accent + '╰' + ('─' * w) + '╯' + reset)
"
    echo ""
}

print_box_card() {
    local color="$1"
    local title="$2"
    local width="${3:-72}"
    python3 -c "
import sys, re
def strip_ansi(text):
    return re.sub(r'\x1b\[[0-9;]*[a-zA-Z]', '', text)

w = int('$width')
text = '''$title'''
col = '''$color'''
vis = len(strip_ansi(text))
pad_l = max(0, (w - vis) // 2)
pad_r = max(0, w - vis - pad_l)
print(col + '╭' + ('─' * w) + '╮\033[0m')
print(col + '│\033[0m' + (' ' * pad_l) + text + (' ' * pad_r) + col + '│\033[0m')
print(col + '╰' + ('─' * w) + '╯\033[0m')
"
}

print_header() {
    local step="$1"
    local title="$2"
    echo -e "${C_BOLD}${C_ACCENT}▶ [${step}] ${C_WHT}${title}${C_RESET}\n"
}

spin_task() {
    local msg="$1"
    local cmd="$2"
    local frames=("⠋" "⠙" "⠹" "⠸" "⠼" "⠴" "⠦" "⠧" "⠇" "⠏")
    local i=0
    local log_file="$TMP_DIR/task_$$.log"

    eval "$cmd" >"$log_file" 2>&1 &
    local pid=$!

    tput civis 2>/dev/null || true
    while kill -0 $pid 2>/dev/null; do
        printf "\r  ${C_CYN}%s${C_RESET} ${C_WHT}%s${C_RESET}\033[K" "${frames[i]}" "$msg"
        i=$(( (i + 1) % 10 ))
        sleep 0.06
    done

    wait $pid
    local res=$?
    tput cnorm 2>/dev/null || true

    if [ $res -eq 0 ]; then
        printf "\r  ${SYM_CHECK} ${C_WHT}%s${C_RESET} ${C_GRY}(Done)${C_RESET}\033[K\n" "$msg"
        return 0
    else
        printf "\r  ${SYM_CROSS} ${C_RED}Failed: %s${C_RESET}\033[K\n" "$msg"
        if [ "$VERBOSE" = true ] || [ -f "$log_file" ]; then
            echo -e "${C_RED}── Error Output ──${C_RESET}"
            sed 's/^/  /' "$log_file" 2>/dev/null || true
            echo -e "${C_RED}──────────────────${C_RESET}"
        fi
        return $res
    fi
}

install_packages() {
    local pkgs="$1"
    [ -z "$pkgs" ] && return 0

    local install_cmd=""

    if [ "$DRY_RUN" = true ]; then
        echo -e "  ${SYM_INFO} ${C_DIM}[Dry Run] Would install dependencies:${C_RESET} ${C_WHT}$pkgs${C_RESET} ${C_DIM}via $SYS_PM${C_RESET}"
        return 0
    fi

    case "$SYS_PM" in
        apt)
            install_cmd="sudo apt-get update -qq && sudo apt-get install -y $pkgs"
            ;;
        pacman)
            install_cmd="sudo pacman -Sy --noconfirm $pkgs"
            ;;
        dnf)
            install_cmd="sudo dnf install -y $pkgs"
            ;;
        yum)
            install_cmd="sudo yum install -y $pkgs"
            ;;
        zypper)
            install_cmd="sudo zypper --non-interactive install $pkgs"
            ;;
        apk)
            install_cmd="sudo apk add --no-cache $pkgs"
            ;;
        xbps)
            install_cmd="sudo xbps-install -Sy $pkgs"
            ;;
        eopkg)
            install_cmd="sudo eopkg install -y $pkgs"
            ;;
        brew)
            install_cmd="brew install $pkgs"
            ;;
        port)
            install_cmd="sudo port install $pkgs"
            ;;
        nix)
            install_cmd="nix-env -i $pkgs"
            ;;
        pkg)
            install_cmd="sudo pkg install -y $pkgs"
            ;;
        pkg_add)
            install_cmd="sudo pkg_add -I $pkgs"
            ;;
        pkgin)
            install_cmd="sudo pkgin -y install $pkgs"
            ;;
        winget)
            install_cmd="winget install $pkgs"
            ;;
        choco)
            install_cmd="choco install $pkgs -y"
            ;;
        scoop)
            install_cmd="scoop install $pkgs"
            ;;
        *)
            echo -e "  ${SYM_WARN} ${C_YLW}Unable to automatically install dependencies ($pkgs) on $SYS_OS. Please install them manually.${C_RESET}"
            return 0
            ;;
    esac

    spin_task "Installing packages ($pkgs)" "$install_cmd"
}

validate_script_syntax() {
    local file="$1"
    [ ! -s "$file" ] && return 1

    local first_line
    first_line=$(head -n 1 "$file" 2>/dev/null || true)
    local second_line
    second_line=$(sed -n '2p' "$file" 2>/dev/null || true)

    if [[ "$first_line" =~ python ]] || [[ "$second_line" =~ exec[[:space:]]+python ]]; then
        python3 -c "
import ast, sys
try:
    with open(sys.argv[1], 'r', encoding='utf-8', errors='ignore') as f:
        ast.parse(f.read())
except Exception:
    sys.exit(1)
" "$file" 2>/dev/null && return 0 || return 1
    fi

    if [[ "$first_line" =~ node ]] && command -v node >/dev/null 2>&1; then
        node -c "$file" 2>/dev/null && return 0 || return 1
    fi

    if [[ "$first_line" =~ (bash|sh|zsh) ]] || [[ ! "$first_line" =~ ^#! ]]; then
        bash -n "$file" 2>/dev/null && return 0 || return 1
    fi

    return 0
}

# --- Windows CMD Shim Generator ---
create_windows_shim() {
    local script_target="$1"
    local script_name
    script_name=$(basename "$script_target")
    local script_dir
    script_dir=$(dirname "$script_target")
    local shim_file="$script_dir/${script_name}.cmd"

    cat << 'EOF' > "$shim_file"
@echo off
setlocal
set SCRIPT_DIR=%~dp0
bash "%SCRIPT_DIR%SCRIPT_PLACEHOLDER" %*
EOF
    sed -i "s/SCRIPT_PLACEHOLDER/$script_name/g" "$shim_file" 2>/dev/null || true
    chmod 755 "$shim_file" 2>/dev/null || true
}

remove_windows_shim() {
    local script_target="$1"
    local script_name
    script_name=$(basename "$script_target")
    local script_dir
    script_dir=$(dirname "$script_target")
    local shim_file="$script_dir/${script_name}.cmd"
    rm -f "$shim_file" 2>/dev/null || true
}

# --- Python Config Engine ---
fetch_and_parse_config() {
    local source="$1"
    mkdir -p "$TMP_DIR" "$BACKUP_DIR"

    export INSTALLER_CFG_SRC="$source"
    export INSTALLER_REG_OUT="$REG"
    export INSTALLER_USER_MODE="$USER_MODE"
    export INSTALLER_TARGET_PREFIX="$TARGET_PREFIX"
    export INSTALLER_SYS_DEFAULT_BIN="$SYS_DEFAULT_BIN"
    export INSTALLER_SYS_USER_BIN="$SYS_USER_BIN"
    export INSTALLER_IS_WINDOWS="$SYS_IS_WINDOWS"

    python3 - << 'EOF'
import json, sys, os, urllib.request

src = os.environ.get('INSTALLER_CFG_SRC', '').strip()
out_file = os.environ.get('INSTALLER_REG_OUT', '')
user_mode = os.environ.get('INSTALLER_USER_MODE', 'false') == 'true'
custom_prefix = os.environ.get('INSTALLER_TARGET_PREFIX', '').strip()
sys_default_bin = os.environ.get('INSTALLER_SYS_DEFAULT_BIN', '/usr/local/bin').strip()
sys_user_bin = os.environ.get('INSTALLER_SYS_USER_BIN', os.path.expanduser('~/.local/bin')).strip()
is_windows = os.environ.get('INSTALLER_IS_WINDOWS', 'false') == 'true'

data = None

if not src:
    if os.path.isfile("config.json"):
        src = "config.json"
    elif os.path.isfile(os.path.expanduser("~/.config/script-installer/config.json")):
        src = os.path.expanduser("~/.config/script-installer/config.json")
    else:
        src = os.environ.get('DEFAULT_CONFIG_URL', 'https://raw.githubusercontent.com/raj5222/Script-Installer/main/config.json')

try:
    if src.startswith(('http://', 'https://')):
        req = urllib.request.Request(
            src, 
            headers={'User-Agent': 'Mozilla/5.0 (Script-Installer-CLI)'}
        )
        with urllib.request.urlopen(req, timeout=12) as response:
            data = json.loads(response.read().decode('utf-8'))
    else:
        with open(os.path.expanduser(src), 'r', encoding='utf-8') as f:
            data = json.load(f)
except Exception as e:
    sys.stderr.write(f"Error loading configuration ({src}): {str(e)}\n")
    sys.exit(1)

scripts = data.get('scripts', [])
if not isinstance(scripts, list):
    sys.stderr.write("Invalid config format: 'scripts' must be a list.\n")
    sys.exit(1)

with open(out_file, 'w', encoding='utf-8') as f:
    for idx, item in enumerate(scripts, 1):
        if not isinstance(item, dict):
            continue
        name = str(item.get('name', '')).strip()
        url = str(item.get('url', '')).strip()
        install_path = str(item.get('install_path', '')).strip()
        desc = str(item.get('description', '')).strip()
        deps = item.get('dependencies', [])
        version = str(item.get('version', '1.0.0')).strip()
        category = str(item.get('category', 'Utility')).strip()

        if not name or not url:
            continue

        if not install_path:
            install_path = os.path.join(sys_default_bin, name)

        if custom_prefix:
            install_path = os.path.join(custom_prefix, os.path.basename(install_path))
        elif user_mode:
            install_path = os.path.join(sys_user_bin, os.path.basename(install_path))
        elif is_windows:
            install_path = os.path.join(sys_default_bin, os.path.basename(install_path))

        if isinstance(deps, list):
            deps_str = ','.join(str(d).strip() for d in deps if str(d).strip())
        else:
            deps_str = ''

        line = f"{idx}|{name}|{url}|{install_path}|{deps_str}|{desc}|{version}|{category}\n"
        f.write(line)

EOF
}

# --- System Diagnostics Report ---
show_system_info() {
    print_banner
    echo -e "${C_BOLD}${C_CYN}Hardware & OS Diagnostics:${C_RESET}\n"
    echo -e "  ${C_BOLD}OS Name:${C_RESET}             ${C_WHT}$SYS_OS${C_RESET}"
    echo -e "  ${C_BOLD}OS Family:${C_RESET}           ${C_WHT}$SYS_FAMILY${C_RESET} (${SYS_DISTRO})"
    echo -e "  ${C_BOLD}OS Version:${C_RESET}          ${C_WHT}${SYS_VERSION:-N/A}${C_RESET}"
    echo -e "  ${C_BOLD}Architecture:${C_RESET}        ${C_CYN}$SYS_ARCH${C_RESET}"
    echo -e "  ${C_BOLD}Kernel Release:${C_RESET}      $SYS_KERNEL"
    echo -e "  ${C_BOLD}WSL Environment:${C_RESET}     $([ "$SYS_IS_WSL" = true ] && echo "${C_GRN}Yes (Windows Subsystem for Linux)${C_RESET}" || echo "${C_GRY}No (Native)${C_RESET}")"
    echo -e "  ${C_BOLD}Package Manager:${C_RESET}     ${C_MAG}$SYS_PM${C_RESET}"
    
    echo -e "\n${C_BOLD}${C_CYN}Paths & Environment:${C_RESET}\n"
    echo -e "  ${C_BOLD}Default System Path:${C_RESET} $SYS_DEFAULT_BIN"
    echo -e "  ${C_BOLD}Default User Path:${C_RESET}   $SYS_USER_BIN"
    echo -e "  ${C_BOLD}Active User:${C_RESET}         $(whoami 2>/dev/null || echo "user") (UID: $(id -u 2>/dev/null || echo "1000"))"
    
    local in_sys_path="${C_RED}Missing from \$PATH ✖${C_RESET}"
    local in_user_path="${C_RED}Missing from \$PATH ✖${C_RESET}"
    [[ ":$PATH:" == *":$SYS_DEFAULT_BIN:"* ]] && in_sys_path="${C_GRN}Present in \$PATH ✔${C_RESET}"
    [[ ":$PATH:" == *":$SYS_USER_BIN:"* ]] && in_user_path="${C_GRN}Present in \$PATH ✔${C_RESET}"
    printf "  %-23s %b\n" "System Path Status:" "$in_sys_path"
    printf "  %-23s %b\n" "User Path Status:" "$in_user_path"

    echo -e "\n${C_BOLD}${C_CYN}Toolchains & Dependencies:${C_RESET}\n"
    echo -e "  ${C_BOLD}Bash:${C_RESET}                $(bash --version 2>/dev/null | head -n 1)"
    echo -e "  ${C_BOLD}Python 3:${C_RESET}            $(python3 --version 2>/dev/null || echo "Missing ✖")"
    echo -e "  ${C_BOLD}cURL:${C_RESET}                $(curl --version 2>/dev/null | head -n 1 || echo "Missing ✖")"
    echo ""
    exit 0
}

# --- CLI Arguments Parser & Help ---
show_help() {
    print_banner
    echo -e "${C_BOLD}USAGE:${C_RESET}"
    echo -e "  ${C_CYN}$0${C_RESET} [OPTIONS] [COMMAND] [TOOLS...]\n"
    
    echo -e "${C_BOLD}COMMANDS:${C_RESET}"
    echo -e "  ${C_GRN}(no args)${C_RESET}             Launch modern interactive TUI selector"
    echo -e "  ${C_GRN}-a, --all${C_RESET}             Install or update all available tools"
    echo -e "  ${C_GRN}-u, --update${C_RESET}          Update all currently installed tools"
    echo -e "  ${C_GRN}-i, --install <TOOLS>${C_RESET} Install specific tools by name or ID (e.g. $0 -i vacuum 2)"
    echo -e "  ${C_GRN}-r, --remove <TOOLS>${C_RESET}  Uninstall/remove specified tools"
    echo -e "  ${C_GRN}-l, --list${C_RESET}            List all available tools and their installation status"
    echo -e "  ${C_GRN}--info <TOOL>${C_RESET}         Display detailed information about a specific tool"
    echo -e "  ${C_GRN}--system, --os${C_RESET}        Display full OS and hardware diagnostics\n"
    
    echo -e "${C_BOLD}OPTIONS:${C_RESET}"
    echo -e "  ${C_YLW}--user${C_RESET}                Install to ${C_WHT}${SYS_USER_BIN}${C_RESET} (no sudo required)"
    echo -e "  ${C_YLW}-p, --prefix <DIR>${C_RESET}    Custom installation destination directory"
    echo -e "  ${C_YLW}-c, --config <SRC>${C_RESET}    Custom config JSON file path or URL"
    echo -e "  ${C_YLW}-d, --dry-run${C_RESET}         Simulate actions without installing or modifying files"
    echo -e "  ${C_YLW}--no-color${C_RESET}            Disable colored terminal output"
    echo -e "  ${C_YLW}-v, --verbose${C_RESET}         Show detailed verbose logs"
    echo -e "  ${C_YLW}-V, --version${C_RESET}         Show version info"
    echo -e "  ${C_YLW}-h, --help${C_RESET}            Display this help message\n"
    
    echo -e "${C_BOLD}SUPPORTED PLATFORMS:${C_RESET}"
    echo -e "  ${C_DOT} ${C_WHT}Ubuntu / Debian / Mint${C_RESET} (via ${C_CYN}apt${C_RESET})"
    echo -e "  ${C_DOT} ${C_WHT}Arch Linux / Manjaro${C_RESET}   (via ${C_CYN}pacman${C_RESET})"
    echo -e "  ${C_DOT} ${C_WHT}Fedora / RHEL / CentOS${C_RESET} (via ${C_CYN}dnf/yum${C_RESET})"
    echo -e "  ${C_DOT} ${C_WHT}Alpine Linux${C_RESET}           (via ${C_CYN}apk${C_RESET})"
    echo -e "  ${C_DOT} ${C_WHT}macOS (Apple Silicon & Intel)${C_RESET} (via ${C_CYN}brew/port${C_RESET})"
    echo -e "  ${C_DOT} ${C_WHT}Windows${C_RESET} (Git Bash, MSYS2, Cygwin, WSL 1 & 2)\n"
    
    echo -e "${C_BOLD}EXAMPLES:${C_RESET}"
    echo -e "  ${C_DGRY}# Interactive UI mode:${C_RESET}"
    echo -e "  ${C_CYN}$0${C_RESET}"
    echo -e "  ${C_DGRY}# Install everything automatically:${C_RESET}"
    echo -e "  ${C_CYN}$0 --all${C_RESET}"
    echo -e "  ${C_DGRY}# Install specific tools in user mode without root:${C_RESET}"
    echo -e "  ${C_CYN}$0 --user vacuum db-toolkit${C_RESET}"
    echo -e "  ${C_DGRY}# Show system diagnostics:${C_RESET}"
    echo -e "  ${C_CYN}$0 --system${C_RESET}\n"
    exit 0
}

parse_cli() {
    while [[ "$#" -gt 0 ]]; do
        case "$1" in
            -h|--help)
                show_help
                ;;
            -V|--version)
                echo "Script Installer v$VERSION ($SYS_OS, $SYS_ARCH)"
                exit 0
                ;;
            -a|--all)
                AUTO_ALL=true
                ;;
            -u|--update)
                UPDATE_ONLY=true
                ;;
            -l|--list)
                SHOW_LIST=true
                ;;
            --system|--os)
                SHOW_SYSTEM=true
                ;;
            --info)
                shift
                SHOW_INFO="$1"
                ;;
            -r|--remove|--uninstall)
                ACTION="uninstall"
                ;;
            -i|--install)
                ACTION="install"
                ;;
            --user)
                USER_MODE=true
                ;;
            -p|--prefix|--dir)
                shift
                TARGET_PREFIX="$1"
                ;;
            -c|--config)
                shift
                CONFIG_SOURCE="$1"
                ;;
            -d|--dry-run)
                DRY_RUN=true
                ;;
            --no-color)
                COLOR_OUTPUT="false"
                setup_colors
                ;;
            -v|--verbose)
                VERBOSE=true
                ;;
            *)
                CLI_TARGETS+=("$1")
                ;;
        esac
        shift
    done
}

# --- System Validation & Environment ---
validate_environment() {
    mkdir -p "$TMP_DIR"

    if ! command -v python3 >/dev/null 2>&1; then
        echo -e " ${SYM_CROSS} ${C_RED}Error: Python 3 is required for JSON processing and script validation.${C_RESET}"
        if [ "$SYS_IS_MACOS" = true ]; then
            echo -e " ${SYM_INFO} ${C_CYN}On macOS, run: brew install python3${C_RESET}"
        elif [ "$SYS_PM" = "apt" ]; then
            echo -e " ${SYM_INFO} ${C_CYN}On Ubuntu/Debian, run: sudo apt-get install -y python3${C_RESET}"
        elif [ "$SYS_PM" = "pacman" ]; then
            echo -e " ${SYM_INFO} ${C_CYN}On Arch, run: sudo pacman -S python${C_RESET}"
        elif [ "$SYS_PM" = "apk" ]; then
            echo -e " ${SYM_INFO} ${C_CYN}On Alpine, run: sudo apk add python3${C_RESET}"
        fi
        exit 1
    fi

    if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
        echo -e " ${SYM_CROSS} ${C_RED}Error: curl or wget is required for downloading scripts.${C_RESET}"
        exit 1
    fi
}

ensure_privileges() {
    local target_dir="$1"
    if [ "$DRY_RUN" = true ] || [ "$USER_MODE" = true ] || [ "$SYS_IS_WINDOWS" = true ]; then
        return 0
    fi

    mkdir -p "$target_dir" 2>/dev/null || true
    if [ ! -w "$target_dir" ] && [ "$EUID" -ne 0 ]; then
        if ! sudo -n true 2>/dev/null; then
            echo -e " ${SYM_INFO} ${C_YLW}Administrator (sudo) privileges required for ${target_dir}...${C_RESET}"
            tput cnorm 2>/dev/null || true
            stty echo 2>/dev/null || true
            if ! sudo -v; then
                echo -e " ${SYM_CROSS} ${C_RED}Failed to acquire sudo privileges.${C_RESET}"
                echo -e " ${SYM_INFO} ${C_CYN}Tip: Run with --user to install to ${SYS_USER_BIN} without root.${C_RESET}"
                exit 1
            fi
            echo -e " ${SYM_CHECK} ${C_GRN}Privileges granted.${C_RESET}\n"
        fi
    fi
}

# --- Inspection & Listing ---
get_script_record() {
    local key="$1"
    for line in "${SCRIPTS[@]}"; do
        IFS='|' read -r i n u d p desc ver cat <<< "$line"
        if [[ "$i" == "$key" ]] || [[ "${n,,}" == "${key,,}" ]]; then
            echo "$line"
            return 0
        fi
    done
    return 1
}

inspect_tool() {
    local target="$1"
    local line
    line=$(get_script_record "$target") || {
        echo -e " ${SYM_CROSS} ${C_RED}Tool '$target' not found in registry.${C_RESET}"
        exit 1
    }

    IFS='|' read -r i n u d p desc ver cat <<< "$line"
    print_banner
    echo -e "${C_BOLD}${C_CYN}Tool Details: ${C_WHT}$n${C_RESET}\n"
    echo -e "  ${C_BOLD}ID:${C_RESET}            #$i"
    echo -e "  ${C_BOLD}Name:${C_RESET}          $n"
    echo -e "  ${C_BOLD}Category:${C_RESET}      $cat"
    echo -e "  ${C_BOLD}Version:${C_RESET}       $ver"
    echo -e "  ${C_BOLD}Description:${C_RESET}   $desc"
    echo -e "  ${C_BOLD}Install Path:${C_RESET}  $d"
    [ "$SYS_IS_WINDOWS" = true ] && echo -e "  ${C_BOLD}Windows Shim:${C_RESET}  ${d}.cmd"
    echo -e "  ${C_BOLD}Source URL:${C_RESET}    ${C_BLU}$u${C_RESET}"
    echo -e "  ${C_BOLD}Dependencies:${C_RESET}  ${p:-None}"
    
    if [ -f "$d" ]; then
        local sz
        sz=$(ls -lh "$d" 2>/dev/null | awk '{print $5}')
        local mod
        mod=$(date -r "$d" "+%Y-%m-%d %H:%M" 2>/dev/null || echo "Installed")
        echo -e "  ${C_BOLD}Status:${C_RESET}        ${C_GRN}● Installed${C_RESET} (${sz:-0B}, modified $mod)"
    else
        echo -e "  ${C_BOLD}Status:${C_RESET}        ${C_GRY}○ Not Installed${C_RESET}"
    fi
    echo ""
    exit 0
}

list_all_tools() {
    print_banner
    echo -e "${C_BOLD}Available Tools in Registry:${C_RESET}\n"
    printf "  ${C_DIM}%-4s %-16s %-18s %-14s %s${C_RESET}\n" "ID" "NAME" "STATUS" "CATEGORY" "DESCRIPTION"
    echo -e "  ${C_DGRY}────────────────────────────────────────────────────────────────────────────────────────${C_RESET}"
    
    for line in "${SCRIPTS[@]}"; do
        IFS='|' read -r i n u d p desc ver cat <<< "$line"
        local st_text="○ Not Installed"
        local st_col="$C_GRY"
        if [ -f "$d" ]; then
            st_text="● Installed"
            st_col="$C_GRN"
        fi
        printf "  ${C_CYN}%-4s${C_RESET} ${C_BOLD}%-16s${C_RESET} ${st_col}%-18s${C_RESET} ${C_MAG}%-14s${C_RESET} ${C_GRY}%s${C_RESET}\n" \
            "#$i" "$n" "$st_text" "[$cat]" "$desc"
    done
    echo ""
    exit 0
}

# --- Next-Gen Dual-Pane Interactive TUI Engine ---
run_interactive_tui() {
    export INSTALLER_REG_FILE="$REG"
    export INSTALLER_OUT_FILE="$SELECTED_OUT"
    export INSTALLER_VERSION="$VERSION"
    export INSTALLER_SYS_OS="$SYS_OS"
    export INSTALLER_SYS_ARCH="$SYS_ARCH"
    export INSTALLER_SYS_PM="$SYS_PM"
    export INSTALLER_USER_MODE="$USER_MODE"
    export INSTALLER_TARGET_PREFIX="$TARGET_PREFIX"
    export INSTALLER_ACTION="$ACTION"

    local tui_script="$TMP_DIR/tui.py"
    cat << 'PY_EOF' > "$tui_script"
import os, sys, time

os.environ.setdefault('ESCDELAY', '25')

try:
    import curses
except ImportError:
    sys.exit(2)

reg_file = os.environ.get('INSTALLER_REG_FILE', '')
out_file = os.environ.get('INSTALLER_OUT_FILE', '')
version = os.environ.get('INSTALLER_VERSION', '2.1.0')
sys_os = os.environ.get('INSTALLER_SYS_OS', 'Linux')
sys_arch = os.environ.get('INSTALLER_SYS_ARCH', 'x86_64')
sys_pm = os.environ.get('INSTALLER_SYS_PM', 'apt')
user_mode = os.environ.get('INSTALLER_USER_MODE', 'false') == 'true'
custom_prefix = os.environ.get('INSTALLER_TARGET_PREFIX', '')
current_action = os.environ.get('INSTALLER_ACTION', 'install')

tools = []
categories = ["All"]
try:
    with open(reg_file, 'r', encoding='utf-8') as f:
        for line in f:
            parts = line.strip().split('|')
            if len(parts) >= 8:
                tool_id, name, url, path, deps, desc, ver, cat = parts[:8]
                is_inst = os.path.isfile(path)
                size_str = ""
                mtime_str = "Not installed"
                if is_inst:
                    try:
                        sz = os.path.getsize(path)
                        if sz > 1048576:
                            size_str = f"{sz/1048576:.1f} MB"
                        elif sz > 1024:
                            size_str = f"{sz/1024:.0f} KB"
                        else:
                            size_str = f"{sz} B"
                        mt = os.path.getmtime(path)
                        mtime_str = time.strftime('%Y-%m-%d %H:%M', time.localtime(mt))
                    except Exception:
                        pass

                if cat and cat not in categories:
                    categories.append(cat)

                tools.append({
                    'id': int(tool_id),
                    'name': name,
                    'url': url,
                    'path': path,
                    'deps': deps if deps else "None",
                    'desc': desc,
                    'ver': ver,
                    'cat': cat,
                    'installed': is_inst,
                    'size': size_str,
                    'mtime': mtime_str,
                    'selected': False
                })
except Exception:
    sys.exit(2)

if not tools:
    sys.exit(2)

def tui_main(stdscr):
    global current_action
    try:
        curses.curs_set(0)
    except Exception:
        pass
    stdscr.keypad(True)

    has_colors = curses.has_colors()
    if has_colors:
        try:
            curses.start_color()
            curses.use_default_colors()
            curses.init_pair(1, curses.COLOR_CYAN, -1)
            curses.init_pair(2, curses.COLOR_GREEN, -1)
            curses.init_pair(3, curses.COLOR_YELLOW, -1)
            curses.init_pair(4, curses.COLOR_MAGENTA, -1)
            curses.init_pair(5, curses.COLOR_BLUE, -1)
            curses.init_pair(6, curses.COLOR_WHITE, -1)
            curses.init_pair(7, curses.COLOR_BLACK, curses.COLOR_CYAN)
            curses.init_pair(8, curses.COLOR_BLACK, curses.COLOR_GREEN)
            curses.init_pair(9, curses.COLOR_BLACK, curses.COLOR_RED)
            curses.init_pair(10, curses.COLOR_RED, -1)
        except Exception:
            pass

    C_CYN = curses.color_pair(1) if has_colors else 0
    C_GRN = curses.color_pair(2) if has_colors else 0
    C_YLW = curses.color_pair(3) if has_colors else 0
    C_MAG = curses.color_pair(4) if has_colors else 0
    C_BLU = curses.color_pair(5) if has_colors else 0
    C_WHT = curses.color_pair(6) if has_colors else 0
    C_SEL = curses.color_pair(7) if has_colors else curses.A_REVERSE
    C_SEL_GRN = curses.color_pair(8) if has_colors else curses.A_REVERSE
    C_SEL_RED = curses.color_pair(9) if has_colors else curses.A_REVERSE
    C_RED = curses.color_pair(10) if has_colors else 0
    C_BOLD = curses.A_BOLD
    C_DIM = curses.A_DIM

    cursor = 0
    cat_idx = 0
    search_mode = False
    search_query = ""

    mode_str = "System"
    if user_mode:
        mode_str = "User (~/.local/bin)"
    elif custom_prefix:
        mode_str = f"Custom ({custom_prefix})"

    def read_action():
        try:
            ch = stdscr.getch()
        except (KeyboardInterrupt, Exception):
            return 'QUIT'

        if ch == -1:
            return None

        # Navigation & Shortcuts
        if ch in (curses.KEY_UP, ord('k'), ord('K'), ord('w'), ord('W')):
            return 'UP'
        if ch in (curses.KEY_DOWN, ord('j'), ord('J'), ord('s'), ord('S')):
            return 'DOWN'
        if ch in (curses.KEY_LEFT, ord('h'), ord('H')):
            return 'CAT_PREV'
        if ch in (curses.KEY_RIGHT, ord('l'), ord('L')):
            return 'CAT_NEXT'
        if ch == 9:  # Tab
            return 'CAT_NEXT'
        if ch == curses.KEY_BTAB:  # Shift-Tab
            return 'CAT_PREV'
        if ch == ord(' '):
            return 'SPACE'
        if ch in (ord('a'), ord('A')):
            return 'ALL'
        if ch in (ord('i'), ord('I')):
            return 'INVERT'
        if ch in (ord('u'), ord('U')):
            return 'TOGGLE_MODE'
        if ch == ord('/'):
            return 'SEARCH'
        if ch in (10, 13, curses.KEY_ENTER):
            return 'ENTER'
        if ch in (ord('q'), ord('Q')):
            return 'QUIT'
        if ch in (curses.KEY_BACKSPACE, 127, 8):
            return 'BACKSPACE'

        # ANSI escape sequences
        if ch == 27:
            stdscr.nodelay(True)
            ch2 = stdscr.getch()
            if ch2 == -1:
                stdscr.nodelay(False)
                return 'ESC'
            if ch2 in (ord('['), ord('O')):
                ch3 = stdscr.getch()
                stdscr.nodelay(False)
                if ch3 in (ord('A'), ord('k')):
                    return 'UP'
                elif ch3 in (ord('B'), ord('j')):
                    return 'DOWN'
                elif ch3 == ord('C'):
                    return 'CAT_NEXT'
                elif ch3 == ord('D'):
                    return 'CAT_PREV'
                elif ch3 == ord('Z'):
                    return 'CAT_PREV'
            stdscr.nodelay(False)
            return 'ESC'

        if 32 <= ch <= 126:
            return ('CHAR', chr(ch))

        return None

    while True:
        max_y, max_x = stdscr.getmaxyx()
        stdscr.erase()

        if max_y < 16 or max_x < 65:
            stdscr.addstr(0, 0, "⚡ Script Installer TUI", C_CYN | C_BOLD)
            stdscr.addstr(2, 0, "Terminal window is too small.", C_YLW | C_BOLD)
            stdscr.addstr(3, 0, f"Current: {max_x}x{max_y} (Required: >= 65x16)", C_DIM)
            stdscr.addstr(5, 0, "Please resize your terminal window or press 'q' to exit.", C_WHT)
            stdscr.refresh()
            ch = stdscr.getch()
            if ch in (ord('q'), ord('Q'), 27):
                tools.clear()
                break
            continue

        box_w = min(max_x - 4, 110)
        start_x = max(1, (max_x - box_w) // 2)

        # 1. Top Modern Header Card
        header_top = "╭" + ("─" * (box_w - 2)) + "╮"
        header_bot = "╰" + ("─" * (box_w - 2)) + "╯"
        
        mode_badge = f"[ INSTALL MODE ]"
        mode_color = C_GRN | C_BOLD
        if current_action == 'uninstall':
            mode_badge = f"[ UNINSTALL MODE ]"
            mode_color = C_RED | C_BOLD

        stdscr.addstr(0, start_x, header_top, C_MAG)
        
        h_line1 = f"  ⚡ SCRIPT INSTALLER & SUITE MANAGER  v{version}"
        stdscr.addstr(1, start_x, "│" + (" " * (box_w - 2)) + "│", C_MAG)
        stdscr.addstr(1, start_x + 2, h_line1, C_CYN | C_BOLD)
        stdscr.addstr(1, start_x + box_w - len(mode_badge) - 3, mode_badge, mode_color)

        num_sel = sum(1 for t in tools if t['selected'])
        h_line2 = f"  Platform: {sys_os} ({sys_arch})  •  PM: {sys_pm}  •  Prefix: {mode_str}  •  Selected: {num_sel}/{len(tools)}"
        stdscr.addstr(2, start_x, "│" + (" " * (box_w - 2)) + "│", C_MAG)
        stdscr.addstr(2, start_x + 2, h_line2[:box_w - 4], C_DIM)
        stdscr.addstr(3, start_x, header_bot, C_MAG)

        # 2. Category Navigation Tabs Bar
        cur_cat = categories[cat_idx]
        tab_y = 4
        stdscr.addstr(tab_y, start_x, " Category: ", C_WHT | C_BOLD)
        curr_tx = start_x + 11
        for i, c in enumerate(categories):
            count_in_cat = len(tools) if c == "All" else sum(1 for t in tools if t['cat'].lower() == c.lower())
            tab_label = f" {c} ({count_in_cat}) "
            if i == cat_idx:
                stdscr.addstr(tab_y, curr_tx, f"[{tab_label}]", C_SEL | C_BOLD)
            else:
                stdscr.addstr(tab_y, curr_tx, f" {tab_label} ", C_DIM)
            curr_tx += len(tab_label) + 3

        # 3. Search / Filter Indicator
        search_y = 5
        if search_mode:
            stdscr.addstr(search_y, start_x, f" 🔍 Search: {search_query}█", C_YLW | C_BOLD)
            stdscr.addstr(search_y, start_x + 14 + len(search_query), "(Press Enter to apply, Esc to reset)", C_DIM)
        elif search_query.strip():
            stdscr.addstr(search_y, start_x, f" 🔍 Filtered by: '{search_query}' (Press '/' to edit, Esc to clear)", C_CYN)
        else:
            stdscr.addstr(search_y, start_x, " Press '/' to filter tools  •  Tab to switch category", C_DIM)

        # 4. Filter Tool List
        active_tools = tools
        if cur_cat != "All":
            active_tools = [t for t in active_tools if t['cat'].lower() == cur_cat.lower()]
        
        if search_query.strip():
            q = search_query.lower()
            active_tools = [t for t in active_tools if q in t['name'].lower() or q in t['desc'].lower() or q in t['cat'].lower() or q in t['deps'].lower()]

        # 5. Dual-Panel Calculation
        panel_y = 7
        avail_height = max_y - panel_y - 4
        left_w = int(box_w * 0.52)
        right_w = box_w - left_w - 1

        # Draw Left Panel (Catalog)
        stdscr.addstr(panel_y - 1, start_x, "╭" + ("─" * (left_w - 2)) + "╮", C_CYN)
        stdscr.addstr(panel_y - 1, start_x + 2, " [ Available Packages ] ", C_WHT | C_BOLD)

        # Draw Right Panel (Inspector Card)
        right_x = start_x + left_w
        stdscr.addstr(panel_y - 1, right_x, "╭" + ("─" * (right_w - 2)) + "╮", C_CYN)
        stdscr.addstr(panel_y - 1, right_x + 2, " [ Package Details & Inspector ] ", C_WHT | C_BOLD)

        if not active_tools:
            stdscr.addstr(panel_y + 2, start_x + 3, "No tools match current criteria.", C_YLW)
            focused_tool = None
        else:
            if cursor >= len(active_tools):
                cursor = len(active_tools) - 1
            if cursor < 0:
                cursor = 0
            focused_tool = active_tools[cursor]

            max_list_items = max(1, avail_height - 1)
            start_scroll = 0
            if cursor >= max_list_items:
                start_scroll = cursor - max_list_items + 1

            for r_idx in range(max_list_items):
                item_idx = start_scroll + r_idx
                cur_y = panel_y + r_idx
                
                # Clear left row background
                stdscr.addstr(cur_y, start_x, "│" + (" " * (left_w - 2)) + "│", C_CYN)

                if item_idx < len(active_tools):
                    t = active_tools[item_idx]
                    is_active = (item_idx == cursor)

                    chk_mark = "✔" if t['selected'] else " "
                    chk_str = f"[{chk_mark}]"
                    
                    st_icon = "●" if t['installed'] else "○"
                    st_color = C_GRN if t['installed'] else C_DIM
                    
                    name_display = f"{t['name']:<13}"
                    ver_badge = f"{t['ver']:<6}"

                    if is_active:
                        sel_style = C_SEL_RED if current_action == 'uninstall' else C_SEL
                        stdscr.addstr(cur_y, start_x + 2, f"┃ {chk_str} {name_display} {ver_badge}", sel_style | C_BOLD)
                        stdscr.addstr(cur_y, start_x + left_w - 5, f"{st_icon} ", sel_style | C_BOLD)
                    else:
                        chk_attr = C_GRN | C_BOLD if t['selected'] else C_DIM
                        stdscr.addstr(cur_y, start_x + 2, "  ", 0)
                        stdscr.addstr(cur_y, start_x + 4, chk_str, chk_attr)
                        stdscr.addstr(cur_y, start_x + 8, f" {name_display} ", C_WHT | C_BOLD)
                        stdscr.addstr(cur_y, start_x + 24, ver_badge, C_MAG)
                        stdscr.addstr(cur_y, start_x + left_w - 4, st_icon, st_color)

        # Draw Right Panel Contents (Inspector Spec Card)
        for r_idx in range(avail_height):
            cur_y = panel_y + r_idx
            stdscr.addstr(cur_y, right_x, "│" + (" " * (right_w - 2)) + "│", C_CYN)

        if focused_tool:
            ry = panel_y + 1
            # Tool title & Category
            stdscr.addstr(ry, right_x + 3, focused_tool['name'], C_CYN | C_BOLD)
            stdscr.addstr(ry, right_x + 3 + len(focused_tool['name']) + 2, f"v{focused_tool['ver']}", C_MAG)
            stdscr.addstr(ry, right_x + right_w - len(focused_tool['cat']) - 6, f"[{focused_tool['cat']}]", C_YLW)
            
            ry += 1
            stdscr.addstr(ry, right_x + 3, "─" * (right_w - 6), C_DIM)
            
            ry += 1
            # Status Badge
            if focused_tool['installed']:
                st_full = f"● Installed ({focused_tool['size']})"
                stdscr.addstr(ry, right_x + 3, "Status: ", C_DIM)
                stdscr.addstr(ry, right_x + 11, st_full, C_GRN | C_BOLD)
            else:
                stdscr.addstr(ry, right_x + 3, "Status: ", C_DIM)
                stdscr.addstr(ry, right_x + 11, "○ Not Installed", C_DIM)
            
            ry += 1
            # Description (word wrap)
            stdscr.addstr(ry, right_x + 3, "Purpose: ", C_DIM)
            desc = focused_tool['desc']
            wrap_w = right_w - 14
            if len(desc) <= wrap_w:
                stdscr.addstr(ry, right_x + 12, desc, C_WHT)
            else:
                stdscr.addstr(ry, right_x + 12, desc[:wrap_w], C_WHT)
                ry += 1
                stdscr.addstr(ry, right_x + 12, desc[wrap_w:wrap_w*2], C_WHT)

            ry += 2
            # Details Fields
            stdscr.addstr(ry, right_x + 3, "Path: ", C_DIM)
            stdscr.addstr(ry, right_x + 9, focused_tool['path'][:right_w - 12], C_CYN)

            ry += 1
            stdscr.addstr(ry, right_x + 3, "Deps: ", C_DIM)
            stdscr.addstr(ry, right_x + 9, focused_tool['deps'][:right_w - 12], C_YLW)

            ry += 1
            stdscr.addstr(ry, right_x + 3, "Modified: ", C_DIM)
            stdscr.addstr(ry, right_x + 13, focused_tool['mtime'], C_DIM)

            ry += 2
            # Action button preview
            if current_action == 'uninstall':
                stdscr.addstr(ry, right_x + 3, "[ Space: Mark for Removal ]", C_RED | C_BOLD)
            else:
                stdscr.addstr(ry, right_x + 3, "[ Space: Mark for Install ]", C_GRN | C_BOLD)

        # Panel Bottom Borders
        panel_bot_y = panel_y + avail_height
        stdscr.addstr(panel_bot_y, start_x, "╰" + ("─" * (left_w - 2)) + "╯", C_CYN)
        stdscr.addstr(panel_bot_y, right_x, "╰" + ("─" * (right_w - 2)) + "╯", C_CYN)

        # 6. Bottom Command Bar Dock
        dock_y = max_y - 2
        key_hints = " [↑/↓] Move  [Space] Select  [Tab] Category  [a] All  [i] Invert  [u] Mode  [/] Search  [Enter] Execute  [q] Quit"
        stdscr.addstr(dock_y, start_x, key_hints[:box_w], C_DIM)

        stdscr.refresh()

        action = read_action()

        if search_mode:
            if action in ('ENTER',):
                search_mode = False
            elif action in ('ESC', 'QUIT'):
                search_mode = False
                search_query = ""
                cursor = 0
            elif action == 'BACKSPACE':
                search_query = search_query[:-1]
                cursor = 0
            elif isinstance(action, tuple) and action[0] == 'CHAR':
                search_query += action[1]
                cursor = 0
            continue

        if action == 'UP':
            if active_tools:
                cursor = (cursor - 1 + len(active_tools)) % len(active_tools)
        elif action == 'DOWN':
            if active_tools:
                cursor = (cursor + 1) % len(active_tools)
        elif action == 'CAT_NEXT':
            cat_idx = (cat_idx + 1) % len(categories)
            cursor = 0
        elif action == 'CAT_PREV':
            cat_idx = (cat_idx - 1 + len(categories)) % len(categories)
            cursor = 0
        elif action == 'SPACE':
            if active_tools and focused_tool:
                focused_tool['selected'] = not focused_tool['selected']
        elif action == 'ALL':
            all_sel = all(t['selected'] for t in active_tools)
            for t in active_tools:
                t['selected'] = not all_sel
        elif action == 'INVERT':
            for t in active_tools:
                t['selected'] = not t['selected']
        elif action == 'TOGGLE_MODE':
            current_action = 'uninstall' if current_action == 'install' else 'install'
        elif action == 'SEARCH':
            search_mode = True
            search_query = ""
        elif action == 'ENTER':
            break
        elif action in ('QUIT', 'ESC'):
            tools.clear()
            break

if __name__ == '__main__':
    try:
        curses.wrapper(tui_main)
    except (KeyboardInterrupt, SystemExit):
        tools.clear()
    except Exception:
        sys.exit(2)

    selected_ids = [str(t['id']) for t in tools if t['selected']]
    with open(out_file, 'w', encoding='utf-8') as f:
        f.write(f"{current_action}\n" + ' '.join(selected_ids))
PY_EOF

    local py_res=0
    if [ -n "$TTY_DEV" ] && [ -e "$TTY_DEV" ]; then
        python3 "$tui_script" < "$TTY_DEV" > "$TTY_DEV" 2>/dev/null
        py_res=$?
    else
        python3 "$tui_script"
        py_res=$?
    fi

    if [ $py_res -eq 2 ]; then
        run_fallback_menu
        return
    elif [ $py_res -ne 0 ]; then
        exit 0
    fi

    SELECTED_INDICES=()
    if [ -f "$SELECTED_OUT" ]; then
        local tui_act
        tui_act=$(sed -n '1p' "$SELECTED_OUT" 2>/dev/null || echo "install")
        [ -n "$tui_act" ] && ACTION="$tui_act"
        
        local raw_ids
        raw_ids=$(sed -n '2p' "$SELECTED_OUT" 2>/dev/null || true)
        if [ -n "$raw_ids" ]; then
            read -ra SELECTED_INDICES <<< "$raw_ids"
        fi
    fi
}

# --- Fallback Simple Menu ---
run_fallback_menu() {
    local count=${#SCRIPTS[@]}
    local opt_all=$((count + 1))
    
    print_banner
    echo -e "${C_BOLD}${C_WHT} [Tool Selection Menu]${C_RESET}\n"
    for line in "${SCRIPTS[@]}"; do
        IFS='|' read -r i n u d p desc ver cat <<< "$line"
        local st_badge="${C_GRY}[○ Not Installed]${C_RESET}"
        [ -f "$d" ] && st_badge="${C_GRN}[●   Installed  ]${C_RESET}"
        printf "  ${C_CYN}%2d)${C_RESET} ${C_BOLD}%-16s${C_RESET} %b  ${C_MAG}[%-10s]${C_RESET} ${C_GRY}%s${C_RESET}\n" "$i" "$n" "$st_badge" "$cat" "$desc"
    done
    printf "\n  ${C_CYN}%2d)${C_RESET} ${C_BOLD}${C_ACCENT}Install / Update ALL Tools${C_RESET}\n" "$opt_all"

    tput cnorm 2>/dev/null || true
    stty echo 2>/dev/null || true

    while true; do
        echo -ne "\n ${C_BOLD}${C_CYN}Selection (e.g. 1 3 or '$opt_all', 'q' to quit) » ${C_RESET}"
        read -r INP < "$TTY_IN" || INP="q"
        [[ "${INP,,}" =~ ^(q|quit|exit)$ ]] && { echo -e " ${SYM_INFO} ${C_BLU}Exiting.${C_RESET}"; exit 0; }
        
        if [[ "$INP" == *"$opt_all"* ]] || [[ "${INP,,}" == "all" ]]; then
            SELECTED_INDICES=($(seq 1 "$count"))
            break
        fi

        local raw_nums
        raw_nums=$(grep -oE '[0-9]+' <<< "$INP" | sort -nu)
        if [ -n "$raw_nums" ]; then
            SELECTED_INDICES=()
            for x in $raw_nums; do
                if [ "$x" -ge 1 ] && [ "$x" -le "$count" ]; then
                    SELECTED_INDICES+=("$x")
                fi
            done
            if [ ${#SELECTED_INDICES[@]} -gt 0 ]; then
                break
            fi
        fi
        echo -e " ${SYM_CROSS} ${C_RED}Invalid input. Please choose valid tool numbers.${C_RESET}"
    done
}

# --- Uninstall Engine ---
execute_uninstallation() {
    print_banner
    print_header "1/2" "Resolving Targets for Removal"
    
    local to_remove=()
    for item in "${TARGET_ITEMS[@]}"; do
        IFS='|' read -r i n u d p desc ver cat <<< "$item"
        if [ -f "$d" ]; then
            to_remove+=("$item")
        else
            echo -e "  ${SYM_INFO} ${C_GRY}Skipping $n (Not installed at $d)${C_RESET}"
        fi
    done

    if [ ${#to_remove[@]} -eq 0 ]; then
        echo -e "\n ${SYM_WARN} ${C_YLW}No installed tools matched for removal.${C_RESET}\n"
        exit 0
    fi

    for item in "${to_remove[@]}"; do
        IFS='|' read -r _ _ _ dest_path _ <<< "$item"
        ensure_privileges "$(dirname "$dest_path")"
    done

    echo ""
    print_header "2/2" "Removing Tools"
    local rm_report=""
    for item in "${to_remove[@]}"; do
        IFS='|' read -r i n u d p desc ver cat <<< "$item"

        if [ "$DRY_RUN" = true ]; then
            echo -e "  ${SYM_INFO} ${C_DIM}[Dry Run] Would remove:${C_RESET} ${C_WHT}$d${C_RESET}"
            rm_report+="  ${SYM_INFO} ${C_WHT}$n${C_RESET} ${C_GRY}would be removed from $d (Simulated)${C_RESET}\n"
            continue
        fi

        local rm_cmd="rm -f '$d'"
        if [ "$SYS_IS_WINDOWS" = false ] && [ ! -w "$(dirname "$d")" ] && [ "$EUID" -ne 0 ]; then
            rm_cmd="sudo rm -f '$d'"
        fi

        if spin_task "Removing $n" "$rm_cmd"; then
            [ "$SYS_IS_WINDOWS" = true ] && remove_windows_shim "$d"
            rm_report+="  ${SYM_CHECK} ${C_WHT}$n${C_RESET} ${C_GRY}removed from $d${C_RESET}\n"
        else
            rm_report+="  ${SYM_CROSS} ${C_RED}$n${C_RESET} ${C_GRY}failed removal${C_RESET}\n"
        fi
    done

    echo ""
    print_box_card "$C_ACCENT2" "${C_BOLD}${C_WHT}UNINSTALLATION SUMMARY${C_RESET}" 72
    echo -e "$rm_report"
}

# --- Installation & Update Engine ---
execute_installation() {
    local start_time
    start_time=$(date +%s)
    
    print_banner
    print_header "1/3" "Resolving & Checking Dependencies ($SYS_PM)"
    
    local all_missing_deps=()
    for item in "${TARGET_ITEMS[@]}"; do
        IFS='|' read -r i n u d deps desc ver cat <<< "$item"
        if [ -n "$deps" ]; then
            IFS=',' read -ra dep_array <<< "$deps"
            for dep in "${dep_array[@]}"; do
                dep=$(echo "$dep" | xargs)
                if [ -n "$dep" ] && ! command -v "$dep" >/dev/null 2>&1; then
                    all_missing_deps+=("$dep")
                fi
            done
        fi
    done

    local unique_deps=""
    if [ ${#all_missing_deps[@]} -gt 0 ]; then
        unique_deps=$(printf "%s\n" "${all_missing_deps[@]}" | sort -u | xargs)
    fi

    if [ -n "$unique_deps" ]; then
        echo -e "  ${SYM_INFO} ${C_YLW}Missing dependencies detected:${C_RESET} ${C_WHT}$unique_deps${C_RESET}"
        install_packages "$unique_deps"
    else
        echo -e "  ${SYM_CHECK} ${C_GRN}All required dependencies are satisfied.${C_RESET}"
    fi

    echo ""
    print_header "2/3" "Fetching & Verifying Script Payloads"
    
    local valid_payloads=()
    for item in "${TARGET_ITEMS[@]}"; do
        IFS='|' read -r i n u d deps desc ver cat <<< "$item"
        local tmp_file="$TMP_DIR/$n.sh"

        local fetch_cmd=""
        if [[ "$u" =~ ^(http://|https://) ]]; then
            fetch_cmd="curl -fsSL --connect-timeout 10 --retry 2 '$u' -o '$tmp_file'"
        elif [ -f "$u" ]; then
            fetch_cmd="cp '$u' '$tmp_file'"
        elif [ -f "./$n.sh" ]; then
            fetch_cmd="cp './$n.sh' '$tmp_file'"
        else
            echo -e "  ${SYM_CROSS} ${C_RED}Cannot locate source for $n ($u)${C_RESET}"
            continue
        fi

        if spin_task "Downloading $n" "$fetch_cmd"; then
            if [ ! -s "$tmp_file" ]; then
                echo -e "  ${SYM_CROSS} ${C_RED}Downloaded file for $n is empty. Skipping.${C_RESET}"
                continue
            fi

            if validate_script_syntax "$tmp_file"; then
                valid_payloads+=("$item")
            else
                echo -e "  ${SYM_CROSS} ${C_RED}Syntax or integrity error detected in $n payload! Aborting install for safety.${C_RESET}"
            fi
        fi
    done

    if [ ${#valid_payloads[@]} -eq 0 ]; then
        echo -e "\n ${SYM_CROSS} ${C_RED}No valid tools could be prepared for installation.${C_RESET}\n"
        exit 1
    fi

    for item in "${valid_payloads[@]}"; do
        IFS='|' read -r _ _ _ dest_path _ <<< "$item"
        ensure_privileges "$(dirname "$dest_path")"
    done

    echo ""
    print_header "3/3" "Deploying Scripts into Destination Paths"
    
    local report_lines=()
    for item in "${valid_payloads[@]}"; do
        IFS='|' read -r i n u d deps desc ver cat <<< "$item"
        local tmp_file="$TMP_DIR/$n.sh"
        local target_dir
        target_dir=$(dirname "$d")
        local need_sudo=false

        mkdir -p "$target_dir" 2>/dev/null || true
        if [ "$SYS_IS_WINDOWS" = false ] && [ ! -w "$target_dir" ] && [ "$EUID" -ne 0 ]; then
            need_sudo=true
        fi

        if [ -f "$d" ]; then
            if cmp -s "$tmp_file" "$d"; then
                echo -e "  ${SYM_INFO} ${C_BLU}$n is already up-to-date${C_RESET} ${C_GRY}($d)${C_RESET}"
                report_lines+=("$(printf "  ${C_BLU}%-18s${C_RESET} ${C_BLU}%-14s${C_RESET} ${C_GRY}%s${C_RESET}" "$n" "Up-to-date" "$d")")
                continue
            else
                cp "$d" "$BACKUP_DIR/$n.bak" 2>/dev/null || true
                local action_type="Updated"
                local action_color="$C_YLW"
            fi
        else
            local action_type="Installed"
            local action_color="$C_GRN"
        fi

        if [ "$DRY_RUN" = true ]; then
            echo -e "  ${SYM_INFO} ${C_DIM}[Dry Run] Would install:${C_RESET} ${C_WHT}$n${C_RESET} ${C_DIM}➜${C_RESET} ${C_WHT}$d${C_RESET}"
            report_lines+=("$(printf "  ${action_color}%-18s${C_RESET} ${action_color}%-14s${C_RESET} ${C_WHT}%s (Dry Run)${C_RESET}" "$n" "$action_type" "$d")")
            continue
        fi

        local deploy_cmd
        if [ "$need_sudo" = true ]; then
            deploy_cmd="sudo mkdir -p '$target_dir' && sudo cp '$tmp_file' '$d' && sudo chmod 755 '$d'"
        else
            deploy_cmd="mkdir -p '$target_dir' && cp '$tmp_file' '$d' && chmod 755 '$d'"
        fi

        if spin_task "${action_type}: $n" "$deploy_cmd"; then
            [ "$SYS_IS_WINDOWS" = true ] && create_windows_shim "$d"
            report_lines+=("$(printf "  ${action_color}%-18s${C_RESET} ${action_color}%-14s${C_RESET} ${C_WHT}%s${C_RESET}" "$n" "$action_type" "$d")")
        else
            if [ -f "$BACKUP_DIR/$n.bak" ]; then
                if [ "$need_sudo" = true ]; then
                    sudo cp "$BACKUP_DIR/$n.bak" "$d" 2>/dev/null || true
                else
                    cp "$BACKUP_DIR/$n.bak" "$d" 2>/dev/null || true
                fi
                echo -e "  ${SYM_WARN} ${C_YLW}Restored previous version of $n after failure.${C_RESET}"
            fi
            report_lines+=("$(printf "  ${C_RED}%-18s${C_RESET} ${C_RED}%-14s${C_RESET} ${C_RED}%s${C_RESET}" "$n" "Failed" "$d")")
        fi
    done

    local elapsed=$(( $(date +%s) - start_time ))
    echo ""
    print_box_card "$C_GRN" "${C_BOLD}${C_WHT}🎉 INSTALLATION PROCESS COMPLETED!${C_RESET}" 72
    
    echo -e "\n${C_BOLD} Deployment Report (${SYS_OS}):${C_RESET}"
    printf "  ${C_DIM}%-18s %-14s %s${C_RESET}\n" "TOOL" "ACTION" "LOCATION"
    echo -e "  ${C_DGRY}────────────────────────────────────────────────────────────────────────${C_RESET}"
    for r in "${report_lines[@]}"; do
        echo -e "$r"
    done
    echo -e "  ${C_DGRY}────────────────────────────────────────────────────────────────────────${C_RESET}"
    echo -e "  ${C_DIM}Platform: ${SYS_OS} (${SYS_ARCH}) • Execution time: ${elapsed}s.${C_RESET}"
}

# --- Main Flow ---
main() {
    parse_cli "$@"
    validate_environment

    if [ "$SHOW_SYSTEM" = true ]; then
        show_system_info
    fi

    fetch_and_parse_config "$CONFIG_SOURCE"
    if [ ! -s "$REG" ]; then
        echo -e " ${SYM_CROSS} ${C_RED}No tools found in registry or failed to load configuration.${C_RESET}"
        exit 1
    fi

    mapfile -t SCRIPTS < "$REG"

    if [ -n "$SHOW_INFO" ]; then
        inspect_tool "$SHOW_INFO"
    fi

    if [ "$SHOW_LIST" = true ]; then
        list_all_tools
    fi

    TARGET_ITEMS=()

    if [ "$AUTO_ALL" = true ]; then
        TARGET_ITEMS=("${SCRIPTS[@]}")
    elif [ "$UPDATE_ONLY" = true ]; then
        for line in "${SCRIPTS[@]}"; do
            IFS='|' read -r i n u d p desc ver cat <<< "$line"
            if [ -f "$d" ]; then
                TARGET_ITEMS+=("$line")
            fi
        done
        if [ ${#TARGET_ITEMS[@]} -eq 0 ]; then
            print_banner
            echo -e " ${SYM_INFO} ${C_YLW}No installed tools were detected to update.${C_RESET}\n"
            exit 0
        fi
    elif [ ${#CLI_TARGETS[@]} -gt 0 ]; then
        for target in "${CLI_TARGETS[@]}"; do
            local record
            if record=$(get_script_record "$target"); then
                TARGET_ITEMS+=("$record")
            else
                echo -e " ${SYM_WARN} ${C_YLW}Unknown tool or ID: '$target' (Skipping)${C_RESET}"
            fi
        done
        if [ ${#TARGET_ITEMS[@]} -eq 0 ]; then
            echo -e " ${SYM_CROSS} ${C_RED}None of the specified tools were found.${C_RESET}"
            exit 1
        fi
    else
        if [ -n "$TTY_IN" ] && [ -t 1 ]; then
            run_interactive_tui
        else
            run_fallback_menu
        fi

        if [ ${#SELECTED_INDICES[@]} -eq 0 ]; then
            echo -e "\n ${SYM_INFO} ${C_BLU}No tools selected. Exiting.${C_RESET}\n"
            exit 0
        fi

        for idx in "${SELECTED_INDICES[@]}"; do
            TARGET_ITEMS+=("${SCRIPTS[$((idx - 1))]}")
        done
    fi

    if [ "$ACTION" == "uninstall" ]; then
        execute_uninstallation
    else
        execute_installation
    fi
}

main "$@"
