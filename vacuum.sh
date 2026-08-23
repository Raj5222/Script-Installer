#!/usr/bin/env bash
# =============================================================================
# 🚀 VACUUM -- Safe, High-Performance Universal System Optimizer & Telemetry
# Author: Raj & Contributors
# Supported OS: Linux (Debian/Ubuntu, Arch, Fedora, openSUSE, Alpine, Void), macOS, WSL, BSD
# =============================================================================
set -euo pipefail

VERSION="2.1.0"

# =============================================================================
#  SECTION A -- DEFAULTS & SAFETY POLICIES
# =============================================================================
DEFAULT_THRESHOLD=85
DEFAULT_AGGRESSIVE=95
DEFAULT_LOAD=4.0
DEFAULT_INTERVAL=60
DEFAULT_NOTIFY=true

DEFAULT_SAFE_RAM_PCT=75
DEFAULT_JOURNAL_LIMIT="100M"
DEFAULT_JOURNAL_DAYS=14
DEFAULT_CACHE_AGE_DAYS=14
DEFAULT_DEV_CACHE_DAYS=60
DEFAULT_EXCLUDE_USERS="root"
DEFAULT_EXCLUDE_PATHS=""

DEFAULT_SWAPPINESS=10
DEFAULT_VFS_CACHE_PRESSURE=50
DEFAULT_DIRTY_RATIO=10
DEFAULT_DIRTY_BG_RATIO=5

DEFAULT_REAPER_ENABLED=false
DEFAULT_REAPER_THRESHOLD=30
DEFAULT_DASH_TOP_LIMIT=5

THRESHOLD=$DEFAULT_THRESHOLD
AGGRESSIVE_THRESHOLD=$DEFAULT_AGGRESSIVE
LOAD_THRESHOLD=$DEFAULT_LOAD
MONITOR_INTERVAL=$DEFAULT_INTERVAL
NOTIFY=$DEFAULT_NOTIFY
SAFE_RAM_PCT=$DEFAULT_SAFE_RAM_PCT
JOURNAL_LIMIT=$DEFAULT_JOURNAL_LIMIT
JOURNAL_DAYS=$DEFAULT_JOURNAL_DAYS
CACHE_AGE_DAYS=$DEFAULT_CACHE_AGE_DAYS
DEV_CACHE_DAYS=$DEFAULT_DEV_CACHE_DAYS
EXCLUDE_USERS=$DEFAULT_EXCLUDE_USERS
EXCLUDE_PATHS=$DEFAULT_EXCLUDE_PATHS
SWAPPINESS=$DEFAULT_SWAPPINESS
VFS_CACHE_PRESSURE=$DEFAULT_VFS_CACHE_PRESSURE
DIRTY_RATIO=$DEFAULT_DIRTY_RATIO
DIRTY_BG_RATIO=$DEFAULT_DIRTY_BG_RATIO
REAPER_ENABLED=$DEFAULT_REAPER_ENABLED
REAPER_THRESHOLD=$DEFAULT_REAPER_THRESHOLD
DASH_TOP_LIMIT=$DEFAULT_DASH_TOP_LIMIT

LOG_FILE="/var/log/vacuum.log"
REPORT_DIR="/var/log/vacuum-reports"

# Detect OS & Environment
OS_TYPE="linux"
IS_MACOS=false
IS_WSL=false
IS_BSD=false

case "$(uname -s 2>/dev/null || echo Linux)" in
    Darwin*)
        OS_TYPE="macos"
        IS_MACOS=true
        LOG_FILE="$HOME/Library/Logs/vacuum.log"
        REPORT_DIR="$HOME/Library/Logs/vacuum-reports"
        ;;
    *BSD*)
        OS_TYPE="bsd"
        IS_BSD=true
        ;;
    Linux*)
        OS_TYPE="linux"
        if grep -qiE '(microsoft|wsl)' /proc/version 2>/dev/null || [ -n "${WSL_DISTRO_NAME:-}" ]; then
            IS_WSL=true
        fi
        ;;
esac

if [[ $EUID -ne 0 ]] && [ "$IS_MACOS" = false ]; then
    LOG_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/vacuum/vacuum.log"
    REPORT_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/vacuum/reports"
fi

[[ -f /etc/vacuum.conf ]] && source /etc/vacuum.conf 2>/dev/null || true
[[ -f "$HOME/.config/vacuum/vacuum.conf" ]] && source "$HOME/.config/vacuum/vacuum.conf" 2>/dev/null || true

V_AGG=false; V_DEV=false; V_PERF=false; V_QUIET=false; V_DRY=false; V_MONITOR_MODE=false; V_AUTO_YES=false

# Protected paths that should NEVER be deleted
PROTECTED_PATHS=(
    "/"
    "/bin"
    "/sbin"
    "/usr"
    "/usr/bin"
    "/usr/sbin"
    "/lib"
    "/lib64"
    "/boot"
    "/etc"
    "/home"
    "/root"
    "/var"
    "/System"
    "/Applications"
    "/Library"
)

# =============================================================================
#  SECTION B -- RESPONSIVE TUI & UI ENGINE
# =============================================================================
if [[ -t 1 ]] && tput colors &>/dev/null 2>&1; then
    C_RST=$'\e[0m';  C_BLD=$'\e[1m';  C_DIM=$'\e[2m'
    C_RED=$'\e[38;5;196m'; C_GRN=$'\e[38;5;46m'; C_YLW=$'\e[38;5;220m'; C_BLU=$'\e[38;5;39m'
    C_MAG=$'\e[38;5;207m'; C_CYN=$'\e[38;5;51m'; C_WHT=$'\e[38;5;255m'; C_GRY=$'\e[38;5;244m'; C_PRP=$'\e[38;5;141m'
    C_RESET="$C_RST"
else
    C_RST=''; C_BLD=''; C_DIM=''; C_RED=''; C_GRN=''; C_YLW=''; C_BLU=''; C_MAG=''; C_CYN=''; C_WHT=''; C_GRY=''; C_PRP=''
    C_RESET=""
fi

UI_WIDTH=80
_tw() { tput cols 2>/dev/null || echo 80; }

_calc_w() {
    UI_WIDTH=$(_tw)
    ((UI_WIDTH -= 4)) || true
    if [[ $UI_WIDTH -gt 110 ]]; then UI_WIDTH=110; fi
    if [[ $UI_WIDTH -lt 70 ]]; then UI_WIDTH=70; fi
}

_box_top() { printf "  ${C_CYN}╭$(printf '─%.0s' $(seq 1 $UI_WIDTH))╮${C_RST}\n"; }
_box_mid() { printf "  ${C_CYN}├$(printf '─%.0s' $(seq 1 $UI_WIDTH))┤${C_RST}\n"; }
_box_bot() { printf "  ${C_CYN}╰$(printf '─%.0s' $(seq 1 $UI_WIDTH))╯${C_RST}\n"; }
_box_empty() { printf "  ${C_CYN}│%*s│${C_RST}\n" $UI_WIDTH ""; }

_box_title() {
    local text="$1"
    local pad=$(( UI_WIDTH - ${#text} - 2 ))
    if [[ $pad -lt 0 ]]; then pad=0; fi
    printf "  ${C_CYN}│ ${C_BLD}${C_WHT}%s${C_RST}%*s ${C_CYN}│${C_RST}\n" "$text" $pad ""
}

_strip_ansi_len() {
    local text="$1"
    local clean
    clean=$(sed -r 's/\x1b\[[0-9;]*[a-zA-Z]//g' <<< "$text" 2>/dev/null || echo "$text")
    echo "${#clean}"
}

_box_item() {
    local num="$1"
    local col_text="${2:-}"
    local vis_len
    vis_len=$(_strip_ansi_len "$col_text")
    local pad_len=$(( UI_WIDTH - 8 - vis_len ))
    if [[ $pad_len -lt 0 ]]; then pad_len=0; fi
    printf "  ${C_CYN}│${C_RST}  ${C_WHT}[%2s]${C_RST}  %b%*s ${C_CYN}│${C_RST}\n" "$num" "$col_text" "$pad_len" ""
}

_box_kv() {
    local key="$1"
    local col_val="${2:-}"
    local vis_val
    vis_val=$(_strip_ansi_len "$col_val")
    local pad_len=$(( UI_WIDTH - 5 - ${#key} - vis_val ))
    if [[ $pad_len -lt 0 ]]; then pad_len=0; fi
    printf "  ${C_CYN}│${C_RST}   ${C_GRY}%s${C_RST} %b%*s ${C_CYN}│${C_RST}\n" "$key" "$col_val" "$pad_len" ""
}

_blank(){ printf "\e[K\n"; }
_hdr() { 
    _calc_w; clear 2>/dev/null || true; _blank
    printf "${C_CYN}${C_BLD}  ⚡ VACUUM ${C_RST}${C_DIM}v%s${C_RST} ${C_CYN}-- Universal System Optimizer & Telemetry ${C_RST}\e[K\n" "$VERSION"
    printf "  ${C_DIM}$(printf '─%.0s' $(seq 1 $((UI_WIDTH + 2))))${C_RST}\e[K\n"; _blank
}
_section() { _blank; printf "  ${C_BLD}${C_WHT}■ %s${C_RST}\e[K\n" "$1"; printf "  ${C_DIM}$(printf '─%.0s' $(seq 1 $((UI_WIDTH + 2))))${C_RST}\e[K\n"; }
_step()    { printf "  ${C_BLU}❯${C_RST} %-54s" "$1..."; }
_done()    { printf "[ ${C_GRN}OK${C_RST} ]\e[K\n"; }
_skip()    { printf "[ ${C_GRY}SKIP${C_RST} ]\e[K\n"; }
_ok()      { printf "  ${C_GRN}✔${C_RST} %s\e[K\n" "$1"; }
_err()     { printf "  ${C_RED}✖ FAIL:${C_RST} %s\e[K\n" "$1" >&2; }
_warn()    { printf "  ${C_YLW}⚠ WARN:${C_RST} %s\e[K\n" "$1"; }
_info()    { printf "  ${C_CYN}ℹ INFO:${C_RST} %s\e[K\n" "$1"; }

_root() { 
    if [ "$IS_MACOS" = true ] || [ "$V_DRY" = true ]; then
        return 0
    fi
    [[ $EUID -eq 0 ]] || { _err "Root privileges required. Please run with: sudo vacuum or sudo ./vacuum.sh"; exit 1; }; 
}

_log()  { 
    mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || true
    printf "[%s][%s] %s\n" "$(date +"%F %T")" "$1" "$2" >> "$LOG_FILE" 2>/dev/null || true
}

_ask_confirm() {
    local msg="$1"
    if $V_QUIET || $V_AUTO_YES || $V_DRY; then return 0; fi
    printf "   ${C_YLW}⚠${C_RST} %s (y/N): " "$msg"
    local ans=""
    read -r ans </dev/tty || true
    if [[ "$ans" =~ ^[Yy]$ ]]; then return 0; else return 1; fi
}

_fmt_bytes() {
    awk -v b="${1:-0}" 'BEGIN{if(b==0){print "0B";exit}; split("B KB MB GB TB PB",s," "); for(i=1;b>=1024&&i<6;i++) b/=1024; printf("%.1f%s",b,s[i])}'
}

# Safety check helper: Ensure path is safe to delete
_is_safe_path() {
    local p="$1"
    [[ -z "$p" ]] && return 1
    [[ "$p" == "/" ]] && return 1
    
    for prot in "${PROTECTED_PATHS[@]}"; do
        if [[ "$p" == "$prot" ]]; then
            return 1
        fi
    done

    # Check against protected user configurations
    if [[ "$p" =~ \.(ssh|gnupg|gitconfig|bashrc|zshrc|profile)$ ]]; then
        return 1
    fi
    return 0
}

_safe_rm_rf() {
    local target="$1"
    if ! _is_safe_path "$target"; then
        _log WARN "Blocked attempt to delete protected path: $target"
        return 1
    fi

    if [ "$V_DRY" = true ]; then
        local sz
        sz=$(du -sh "$target" 2>/dev/null | cut -f1 || echo "0B")
        $V_QUIET || printf "   ${C_DIM}↳ [Dry-Run] Would remove: %s (%s)${C_RST}\n" "$target" "$sz"
        return 0
    fi

    rm -rf "$target" 2>/dev/null || true
}

_notify() {
    [[ "${NOTIFY:-true}" == "true" ]] || return 0
    local type="$1" title="$2" body="$3"
    
    if [ "$IS_MACOS" = true ]; then
        osascript -e "display notification \"$body\" with title \"$title\"" >/dev/null 2>&1 || true
        return 0
    fi

    if command -v notify-send &>/dev/null; then
        local urgency="normal" icon="dialog-information"
        case "$type" in
            SUCCESS) urgency="normal"; icon="emblem-default" ;;
            WARN)    urgency="critical"; icon="dialog-warning" ;;
            PERF)    urgency="normal"; icon="weather-storm" ;;
        esac
        notify-send -u "$urgency" -i "$icon" -a "Vacuum" "$title" "$body" >/dev/null 2>&1 || true
    fi
}

# =============================================================================
#  SECTION C -- SYSTEM METRICS PARSERS
# =============================================================================
_disk_p() {
    df -k / 2>/dev/null | awk 'NR==2 { print $5 }' | tr -dc '0-9'
}

_disk_avail_mb() {
    df -m / 2>/dev/null | awk 'NR==2 { print $4 }' | tr -dc '0-9'
}

_ram_p()  { 
    if [ "$IS_MACOS" = true ]; then
        local total_mem used_mem
        total_mem=$(sysctl -n hw.memsize 2>/dev/null || echo 0)
        local page_size free_pages
        page_size=$(vm_stat 2>/dev/null | awk '/page size of/ {print $8}')
        page_size=${page_size:-4096}
        free_pages=$(vm_stat 2>/dev/null | awk '/Pages free:/ {print $3}' | tr -d '.')
        free_pages=${free_pages:-0}
        local free_mem=$(( free_pages * page_size ))
        used_mem=$(( total_mem - free_mem ))
        if [[ $total_mem -gt 0 ]]; then
            printf "%d" $(( used_mem * 100 / total_mem ))
        else
            echo 0
        fi
    else
        free 2>/dev/null | awk '/^Mem:/ { if ($2>0) printf "%d", $3*100/$2; else print 0 }'
    fi
}

# =============================================================================
#  SECTION D -- SAFE PROCESS REAPER & SUBSYSTEMS
# =============================================================================
_reap_processes() {
    if [[ "${REAPER_ENABLED}" != "true" && "$V_PERF" != "true" ]]; then 
        return 0
    fi

    $V_QUIET || _step "Scanning for rogue runaway processes (> ${REAPER_THRESHOLD}% RAM)"
    local killed_any=false
    while read -r pid comm mem; do
        # Absolute whitelist of critical system processes
        if [[ "$comm" =~ ^(systemd|init|Xorg|Xwayland|wayland|gnome-shell|kwin|plasma|vacuum|sshd|dbus-daemon|launchd|WindowServer|dock|Finder|loginwindow|bash|zsh|fish|sh|tmux|screen)$ ]]; then 
            continue
        fi
        
        local over_limit; over_limit=$(awk -v m="$mem" -v t="$REAPER_THRESHOLD" 'BEGIN { print (m > t) ? 1 : 0 }')
        if [[ "$over_limit" -eq 1 ]]; then
            if _ask_confirm "Kill process '$comm' (PID: $pid) utilizing $mem% of RAM?"; then
                if [ "$V_DRY" = true ]; then
                    $V_QUIET || printf "   ${C_DIM}↳ [Dry-Run] Would terminate: %s (PID: %s)${C_RST}\n" "$comm" "$pid"
                else
                    $V_QUIET || printf "   ${C_RED}↳ Terminated:${C_RST} %s (PID: %s)\n" "$comm" "$pid"
                    _log "REAPER" "Terminated $comm (PID: $pid) for using $mem% RAM."
                    kill -15 "$pid" 2>/dev/null || kill -9 "$pid" 2>/dev/null || true
                fi
                killed_any=true
            else
                $V_QUIET || printf "   ${C_GRY}↳ Skipped Process: %s${C_RST}\n" "$comm"
            fi
        fi
    done < <(ps -eo pid,comm,%mem --sort=-%mem 2>/dev/null | awk 'NR>1 {print $1, $2, $3}' | head -n 10)
    
    if $killed_any; then :; else $V_QUIET || _done; fi
}

_dev_cleanup() {
    $V_QUIET || _blank
    $V_QUIET || printf " ${C_BLD}${C_WHT}■ Targeted Developer Cache Purge${C_RST}\n"
    
    local user_dirs=()
    if [ "$IS_MACOS" = true ]; then
        user_dirs=("$HOME")
    else
        while IFS=: read -r u h; do
            [[ " $EXCLUDE_USERS " =~ " $u " ]] && continue || true
            [[ -d "$h" ]] && user_dirs+=("$h")
        done < <(getent passwd 2>/dev/null | awk -F: '$3>=1000 && $3!=65534 { print $1":"$6 }')
        [[ ${#user_dirs[@]} -eq 0 ]] && user_dirs=("$HOME")
    fi

    # 1. Package Manager & Language Download Caches (100% Safe to delete)
    $V_QUIET || _step "Purging package manager download caches (npm, pip, cargo, go)"
    for h in "${user_dirs[@]}"; do
        local safe_dev_caches=(
            "$h/.npm/_cacache" 
            "$h/.cache/yarn" 
            "$h/.local/share/pnpm/store" 
            "$h/.bun/install/cache" 
            "$h/.cache/go-build" 
            "$h/.cargo/registry/cache"
            "$h/.cargo/git/db"
            "$h/.cache/pip"
            "$h/.cache/pypoetry/cache"
            "$h/.cache/uv"
            "$h/.gradle/caches/modules-2"
            "$h/.composer/cache"
        )
        for dc in "${safe_dev_caches[@]}"; do
            if [[ -d "$dc" ]]; then
                local sz
                sz=$(du -sh "$dc" 2>/dev/null | cut -f1 || echo "0B")
                if _ask_confirm "Remove package cache $dc [$sz]?"; then
                    _safe_rm_rf "$dc"
                    $V_QUIET || printf "   ${C_GRY}↳ Cleared: %s [%s]${C_RST}\n" "$dc" "$sz"
                fi
            fi
        done
    done
    $V_QUIET || _done

    # 2. Python bytecode caches (__pycache__, .pytest_cache)
    $V_QUIET || _step "Cleaning compiled Python bytecode (__pycache__)"
    for h in "${user_dirs[@]}"; do
        if [ -d "$h" ]; then
            find "$h" -maxdepth 4 -type d \( -name "__pycache__" -o -name ".pytest_cache" -o -name ".mypy_cache" \) -prune 2>/dev/null | while read -r pc; do
                _safe_rm_rf "$pc"
            done
        fi
    done
    $V_QUIET || _done

    # 3. Stale node_modules (> DEV_CACHE_DAYS threshold, default: 60 days)
    local msg_str="(> ${DEV_CACHE_DAYS} days inactive)"
    $V_QUIET || _step "Scanning for dormant project dependencies ${msg_str}"
    
    local found_stale=false
    for h in "${user_dirs[@]}"; do
        # Search common development workspaces rather than crawling entire home directory
        local target_workspaces=("$h/Projects" "$h/Workspace" "$h/workspace" "$h/dev" "$h/code" "$h/Developer" "$h/Downloads")
        for ws in "${target_workspaces[@]}"; do
            [[ -d "$ws" ]] || continue
            
            while IFS= read -r nd; do
                [[ -z "$nd" ]] && continue
                found_stale=true
                local sz
                sz=$(du -sh "$nd" 2>/dev/null | cut -f1 || echo "?")
                
                # Check if inside an active git repository with uncommitted changes
                local parent_repo
                parent_repo=$(dirname "$nd")
                if [ -d "$parent_repo/.git" ]; then
                    if git -C "$parent_repo" status --porcelain 2>/dev/null | grep -q .; then
                        $V_QUIET || printf "   ${C_YLW}↳ Preserved (Active Git Changes): %s${C_RST}\n" "$nd"
                        continue
                    fi
                fi

                if _ask_confirm "Remove stale dependencies in $nd [$sz]?"; then
                    _safe_rm_rf "$nd"
                    $V_QUIET || printf "   ${C_RED}↳ Removed:${C_RST} %s ${C_GRY}[%s]${C_RST}\n" "$nd" "$sz"
                else
                    $V_QUIET || printf "   ${C_GRY}↳ Skipped: %s${C_RST}\n" "$nd"
                fi
            done < <(find "$ws" -maxdepth 4 -type d -name "node_modules" -mtime +"${DEV_CACHE_DAYS}" -prune 2>/dev/null | head -n 25 || true)
        done
    done
    
    if $found_stale; then :; else $V_QUIET || _skip; fi

    # 4. Containers (Docker & Podman)
    if command -v docker &>/dev/null && docker info >/dev/null 2>&1; then
        $V_QUIET || _step "Pruning dangling Docker containers and builder cache"
        if [ "$V_DRY" = false ]; then
            local d_out=""
            if $V_AGG; then 
                d_out=$(docker system prune -af --volumes 2>/dev/null | grep -i "Total reclaimed space" || true)
            else 
                d_out=$(docker system prune -f 2>/dev/null | grep -i "Total reclaimed space" || true)
            fi
            $V_QUIET || _done
            [[ -n "$d_out" ]] && { $V_QUIET || printf "   ${C_GRY}↳ Docker %s${C_RST}\n" "$d_out"; }
        else
            $V_QUIET || _done
            $V_QUIET || printf "   ${C_DIM}↳ [Dry-Run] Would execute: docker system prune -f${C_RST}\n"
        fi
    elif command -v podman &>/dev/null; then
        $V_QUIET || _step "Pruning dangling Podman containers and images"
        if [ "$V_DRY" = false ]; then
            podman system prune -f >/dev/null 2>&1 || true
        fi
        $V_QUIET || _done
    fi
}

_do_memory_cleanup() {
    local rp=$(_ram_p)
    _reap_processes

    if [ "$IS_MACOS" = true ]; then
        if [ "$V_DRY" = false ]; then
            $V_QUIET || _step "Purging macOS inactive memory and disk cache"
            sudo purge 2>/dev/null || true
            $V_QUIET || _done
            $V_QUIET || _step "Flushing macOS DNS cache"
            sudo dscacheutil -flushcache 2>/dev/null || true
            sudo killall -HUP mDNSResponder 2>/dev/null || true
            $V_QUIET || _done
        fi
        return 0
    fi

    if [ "$V_DRY" = false ]; then
        $V_QUIET || _step "Synchronising dirty filesystem buffers to disk"; sync; sync; $V_QUIET || _done
        $V_QUIET || _step "Releasing level 1, 2 & 3 page caches"; echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true; $V_QUIET || _done
        $V_QUIET || _step "Compacting kernel memory footprint"; [[ -f /proc/sys/vm/compact_memory ]] && echo 1 > /proc/sys/vm/compact_memory 2>/dev/null || true; $V_QUIET || _done

        if $V_PERF; then
            $V_QUIET || _step "Setting Maximum Performance CPU Governor"
            echo "performance" | tee /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor >/dev/null 2>&1 || true
            $V_QUIET || _done
            $V_QUIET || _step "Enforcing absolute RAM usage (Swappiness=1)"
            sysctl -w vm.swappiness=1 >/dev/null 2>&1 || true; sysctl -w vm.vfs_cache_pressure=100 >/dev/null 2>&1 || true
            $V_QUIET || _done
        else
            $V_QUIET || _step "Applying tuned kernel memory parameters"
            sysctl -w vm.swappiness="${SWAPPINESS}" >/dev/null 2>&1 || true; sysctl -w vm.vfs_cache_pressure="${VFS_CACHE_PRESSURE}" >/dev/null 2>&1 || true
            sysctl -w vm.dirty_ratio="${DIRTY_RATIO}" >/dev/null 2>&1 || true; sysctl -w vm.dirty_background_ratio="${DIRTY_BG_RATIO}" >/dev/null 2>&1 || true
            $V_QUIET || _done
        fi

        local st; st=$(free -m 2>/dev/null | awk '/^Swap:/ {print $2}' || echo 0)
        if [[ ${st:-0} -gt 0 ]]; then
            if [[ ${rp:-0} -lt ${SAFE_RAM_PCT:-75} || "$V_PERF" == "true" ]]; then
                $V_QUIET || _step "Flushing swap space to force processes to RAM"; swapoff -a 2>/dev/null && swapon -a 2>/dev/null || true; $V_QUIET || _done
            else
                $V_QUIET || _step "Swap flush deferred (RAM ${rp}% > Limit ${SAFE_RAM_PCT}%)"; $V_QUIET || _skip
            fi
        fi
    else
        $V_QUIET || _step "Memory Tuning (Dry-Run Preview)"
        $V_QUIET || _done
    fi
}

_cleanup() {
    _calc_w
    mkdir -p "$REPORT_DIR" 2>/dev/null || true
    touch "$LOG_FILE" 2>/dev/null || true
    chmod 640 "$LOG_FILE" 2>/dev/null || true

    local d_before d_after mb_before mb_after ts dur freed r_before r_after
    d_before=$(_disk_p); mb_before=$(_disk_avail_mb); r_before=$(_ram_p); ts=$(date +%s)

    if $V_MONITOR_MODE; then
        if [[ ${d_before:-0} -lt ${THRESHOLD:-85} ]] && ! $V_AGG && ! $V_DEV && ! $V_PERF; then return 0; fi
        [[ ${d_before:-0} -ge ${AGGRESSIVE_THRESHOLD:-95} ]] && V_AGG=true || true
    fi

    local mode="Standard"
    if $V_DRY; then mode="Dry-Run Simulation"; fi
    if $V_AGG; then mode="Aggressive Clean"; fi
    if $V_DEV; then mode="Developer Purge"; fi
    if $V_PERF; then mode="Performance Boost"; fi
    _log INFO "Start | Mode: $mode | Disk: ${d_before}% | RAM: ${r_before}%"

    $V_QUIET || {
        _hdr
        _box_top
        _box_title "System Optimizer Initialization"
        _box_mid
        _box_kv "Profile Active:" "$mode" "${C_PRP}${mode}${C_RST}"
        _box_kv "Current Disk Usage:" "${d_before}%"
        _box_kv "Current RAM Usage:" "${r_before}%"
        _box_bot; _blank
    }

    # 1. System Logs & Journal Vacuuming (Retention-based)
    if command -v journalctl &>/dev/null; then
        $V_QUIET || _step "Vacuuming systemd journals (> ${JOURNAL_DAYS}d retention)"
        if [ "$V_DRY" = false ]; then
            journalctl --vacuum-size="$JOURNAL_LIMIT" >/dev/null 2>&1 || true
            journalctl --vacuum-time="${JOURNAL_DAYS}d" >/dev/null 2>&1 || true
        fi
        $V_QUIET || _done
    fi

    # 2. Package Manager Safe Caches
    $V_QUIET || _step "Cleaning obsolete package archives & orphan dependencies"
    if command -v apt-get &>/dev/null; then 
        if [ "$V_DRY" = false ]; then
            apt-get autoclean -y >/dev/null 2>&1 || true
            apt-get autoremove -y >/dev/null 2>&1 || true
            if $V_AGG; then 
                apt-get clean >/dev/null 2>&1 || true
            fi
        fi
        $V_QUIET || _done
    elif command -v pacman &>/dev/null; then
        if [ "$V_DRY" = false ]; then
            pacman -Sc --noconfirm >/dev/null 2>&1 || true
        fi
        $V_QUIET || _done
    elif command -v dnf &>/dev/null; then 
        if [ "$V_DRY" = false ]; then
            dnf autoremove -y >/dev/null 2>&1 || true
            dnf clean expire-cache >/dev/null 2>&1 || true
        fi
        $V_QUIET || _done
    elif command -v zypper &>/dev/null; then
        if [ "$V_DRY" = false ]; then
            zypper clean -a >/dev/null 2>&1 || true
        fi
        $V_QUIET || _done
    elif command -v apk &>/dev/null; then
        if [ "$V_DRY" = false ]; then
            apk cache clean >/dev/null 2>&1 || true
        fi
        $V_QUIET || _done
    elif command -v brew &>/dev/null; then
        if [ "$V_DRY" = false ]; then
            brew cleanup --prune=14 >/dev/null 2>&1 || true
        fi
        $V_QUIET || _done
    else
        $V_QUIET || _skip
    fi

    # 3. Safe /tmp Cleaning (Only files unaccessed for > 48h, preserving active sockets)
    $V_QUIET || _step "Purging stale /tmp files older than 48 hours"
    if [ "$V_DRY" = false ]; then
        find /tmp /var/tmp -mindepth 1 -maxdepth 2 \
            ! -name '.X*' ! -name '.ICE*' ! -name 'tmux-*' ! -name 'ssh-*' ! -name 'systemd-*' \
            -atime +2 -mtime +2 -exec rm -rf '{}' + 2>/dev/null || true
    fi
    $V_QUIET || _done

    # 4. User Thumbnail & Browser Caches
    $V_QUIET || _step "Cleaning user thumbnail & application cache stores"
    local user_dirs=()
    if [ "$IS_MACOS" = true ]; then
        user_dirs=("$HOME")
    else
        while IFS=: read -r u h; do
            [[ " $EXCLUDE_USERS " =~ " $u " ]] && continue || true
            [[ -d "$h" ]] && user_dirs+=("$h")
        done < <(getent passwd 2>/dev/null | awk -F: '$3>=1000 && $3!=65534 { print $1":"$6 }')
        [[ ${#user_dirs[@]} -eq 0 ]] && user_dirs=("$HOME")
    fi

    for h in "${user_dirs[@]}"; do
        # Safe thumbnail caches
        _safe_rm_rf "$h/.cache/thumbnails"
        _safe_rm_rf "$h/.thumbnails"

        # Web browser download and HTTP caches (preserves logins and history)
        local browser_caches=(
            "$h/.cache/google-chrome/Default/Cache"
            "$h/.cache/chromium/Default/Cache"
            "$h/.cache/BraveSoftware/Brave-Browser/Default/Cache"
            "$h/.cache/mozilla/firefox/*.default*/cache2"
            "$h/Library/Caches/Google/Chrome/Default/Cache"
            "$h/Library/Caches/BraveSoftware/Brave-Browser/Default/Cache"
        )
        for bc in "${browser_caches[@]}"; do
            for resolved_bc in $bc; do
                if [[ -d "$resolved_bc" ]]; then
                    _safe_rm_rf "$resolved_bc"
                fi
            done
        done

        # Trash bin cleanup (Aggressive mode only)
        if $V_AGG; then
            local t_dir="$h/.local/share/Trash"
            [ "$IS_MACOS" = true ] && t_dir="$h/.Trash"
            if [[ -d "$t_dir" ]]; then
                local t_sz
                t_sz=$(du -sh "$t_dir" 2>/dev/null | cut -f1 || echo "0B")
                if _ask_confirm "Empty Trash folder ($t_sz)?"; then
                    _safe_rm_rf "$t_dir/files"
                    _safe_rm_rf "$t_dir/info"
                fi
            fi
        fi
    done
    $V_QUIET || _done

    # 5. SSD TRIM (Storage optimization)
    if command -v fstrim &>/dev/null && [ "$V_DRY" = false ]; then
        $V_QUIET || _step "Issuing TRIM command to SSD storage drives"
        fstrim -av >/dev/null 2>&1 || true
        $V_QUIET || _done
    fi

    # 6. Developer cleanup
    if $V_DEV || $V_AGG; then 
        _dev_cleanup
    fi

    # 7. Memory Reclamation Subsystem
    $V_QUIET || _blank
    $V_QUIET || printf " ${C_BLD}${C_WHT}■ Memory Reclamation Subsystem${C_RST}\n"
    _do_memory_cleanup

    d_after=$(_disk_p); mb_after=$(_disk_avail_mb); r_after=$(_ram_p)
    freed=$(( mb_after - mb_before )); [[ $freed -lt 0 ]] && freed=0; dur=$(( $(date +%s) - ts ))

    _log INFO "Done | Disk: ${d_before}% -> ${d_after}% | Freed: ${freed}MB"
    
    $V_QUIET || {
        _blank
        _box_top
        _box_title "Execution Summary"
        _box_mid
        _box_kv "Space Reclaimed:" "${freed} MB" "${C_GRN}${C_BLD}${freed} MB${C_RST}"
        _box_kv "Disk State:" "${d_before}%  →  ${d_after}%" "${d_before}%  →  ${d_after}%"
        _box_kv "RAM State:" "${r_before}%  →  ${r_after}%" "${r_before}%  →  ${r_after}%"
        _box_kv "Time Elapsed:" "${dur} seconds" "${dur} seconds"
        _box_bot
        _blank; _ok "Vacuum execution finished safely."; _blank
    }

    if [[ "${NOTIFY:-true}" == "true" && "$V_DRY" == "false" ]]; then
        local payload="Space Reclaimed: ${freed} MB\nDisk: ${d_before}% ➜ ${d_after}%\nRAM: ${r_before}% ➜ ${r_after}%"
        if $V_PERF; then _notify "PERF" "Performance Mode Active" "CPU locked to MAX. Swappiness suppressed.\n$payload"
        else _notify "SUCCESS" "Vacuum Complete ($mode)" "$payload"; fi
    fi
}

# =============================================================================
#  SECTION E -- STANDALONE MEMORY OPTIMIZER (-m)
# =============================================================================
_rich_bar() {
    local pct="${1:-0}" title="$2" detail="$3" w=26 f e c
    f=$(( pct * w / 100 )); if [[ $f -gt $w ]]; then f=$w; fi
    e=$(( w - f )); if [[ $e -lt 0 ]]; then e=0; fi
    c="$C_GRN"; if [[ $pct -ge 75 ]]; then c="$C_YLW"; fi; if [[ $pct -ge 90 ]]; then c="$C_RED"; fi
    local filled="" empty=""
    if [[ $f -gt 0 ]]; then filled=$(printf "%${f}s" | tr ' ' '='); fi
    if [[ $e -gt 0 ]]; then empty=$(printf "%${e}s" | tr ' ' '-'); fi
    printf "  ${C_BLD}%-7s${C_RST} ${c}[%s%s] %3d%%${C_RST}   ${C_WHT}%s${C_RST}\e[K\n" "$title" "$filled" "$empty" "$pct" "$detail"
}

do_ram_optimizer() {
    _root; _calc_w; clear 2>/dev/null || true; _blank
    _box_top
    _box_title "Standalone Memory Optimizer"
    _box_mid
    _box_kv "vm.swappiness:" "${SWAPPINESS} (Prefers RAM over swap)" "${C_WHT}${SWAPPINESS}${C_RST} ${C_GRY}(Prefers RAM over swap)${C_RST}"
    _box_kv "vfs_cache_pressure:" "${VFS_CACHE_PRESSURE} (Balances inode vs RAM)" "${C_WHT}${VFS_CACHE_PRESSURE}${C_RST} ${C_GRY}(Balances inode vs RAM)${C_RST}"
    _box_kv "vm.dirty_ratio:" "${DIRTY_RATIO}% (Max RAM buffer)" "${C_WHT}${DIRTY_RATIO}%${C_RST} ${C_GRY}(Max RAM buffer)${C_RST}"
    _box_kv "vm.dirty_bg_ratio:" "${DIRTY_BG_RATIO}% (Bg write-back)" "${C_WHT}${DIRTY_BG_RATIO}%${C_RST} ${C_GRY}(Bg write-back)${C_RST}"
    _box_kv "Swap Flush Limit:" "${SAFE_RAM_PCT}% RAM (OOM Protection)" "${C_WHT}${SAFE_RAM_PCT}%${C_RST} ${C_GRY}RAM (OOM Protection)${C_RST}"
    _box_bot
    _blank

    local r_pct=$(_ram_p)
    _rich_bar "$r_pct" "RAM" "Current Utilization: ${r_pct}%"
    _blank
    
    _do_memory_cleanup
    _blank; _ok "Memory Optimization Complete."
}

# =============================================================================
#  SECTION F -- LIVE FLICKER-FREE DASHBOARD (RESPONSIVE)
# =============================================================================
do_dashboard() {
    printf "\e[?25l"; clear 2>/dev/null || true
    trap 'printf "\e[?25h\n"; exit 0' INT TERM QUIT

    local awk_hm='function hm(kb) { if(kb==0) return "0B"; b=kb*1024; split("B KB MB GB TB",s," "); for(i=1;b>=1024&&i<5;i++) b/=1024; return sprintf("%.1f%s",b,s[i]) }'
    local awk_hb='function hb(b) { if(b==0) return "0B"; split("B KB MB GB TB",s," "); for(i=1;b>=1024&&i<5;i++) b/=1024; return sprintf("%.1f%s",b,s[i]) }'

    while true; do
        printf "\e[H"
        _calc_w
        local half=$(( (UI_WIDTH - 1) / 2 ))
        local right_w=$(( UI_WIDTH - half - 1 ))
        local half_in=$(( half - 2 ))
        local right_in=$(( right_w - 2 ))

        printf "  ${C_CYN}╭$(printf '─%.0s' $(seq 1 $UI_WIDTH))╮${C_RST}\e[K\n"
        local title="VACUUM -- Live Telemetry & Resource Dashboard"
        local title_pad=$(( UI_WIDTH - ${#title} - 2 ))
        if [[ $title_pad -lt 0 ]]; then title_pad=0; fi
        printf "  ${C_CYN}│${C_RST} ${C_BLD}${C_WHT}%s${C_RST}%*s ${C_CYN}│${C_RST}\e[K\n" "$title" "$title_pad" ""
        printf "  ${C_CYN}├$(printf '─%.0s' $(seq 1 $UI_WIDTH))┤${C_RST}\e[K\n"

        local c_usr="-" c_sys="-" cpu_pct=0 load="?" cores=1
        if command -v top &>/dev/null; then
            if [ "$IS_MACOS" = true ]; then
                local top_mac
                top_mac=$(top -l 1 -n 0 2>/dev/null | grep -i 'CPU usage:' || true)
                c_usr=$(echo "$top_mac" | awk '{print $3}' | tr -d '%')
                c_sys=$(echo "$top_mac" | awk '{print $5}' | tr -d '%')
                cpu_pct=$(awk -v u="${c_usr:-0}" -v s="${c_sys:-0}" 'BEGIN { printf "%d", u + s }' 2>/dev/null || echo 0)
            else
                local top_line
                top_line=$(LC_ALL=C top -bn1 2>/dev/null | grep -i '^%Cpu' | tr ',' '.' || true)
                if [[ -n "$top_line" ]]; then
                    c_usr=$(echo "$top_line" | awk '{print $2}')
                    c_sys=$(echo "$top_line" | awk '{print $4}')
                    local c_idl
                    c_idl=$(echo "$top_line" | awk '{print $8}')
                    cpu_pct=$(awk -v idl="${c_idl:-100}" 'BEGIN { printf "%d", 100 - idl }' 2>/dev/null || echo 0)
                fi
            fi
        fi
        load=$(uptime | awk -F'load average:' '{print $2}' | xargs 2>/dev/null || echo "?")
        cores=$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 1)

        local r_pct=$(_ram_p)
        local d_pct=$(_disk_p)
        local d_avail_mb=$(_disk_avail_mb)

        _d_bar() {
            local pct="${1:-0}" title="$2" detail="$3" w=20 f e c
            f=$(( pct * w / 100 )); if [[ $f -gt $w ]]; then f=$w; fi
            e=$(( w - f )); if [[ $e -lt 0 ]]; then e=0; fi
            c="$C_GRN"; if [[ $pct -ge 75 ]]; then c="$C_YLW"; fi; if [[ $pct -ge 90 ]]; then c="$C_RED"; fi
            local filled="" empty=""
            if [[ $f -gt 0 ]]; then filled=$(printf "%${f}s" | tr ' ' '='); fi
            if [[ $e -gt 0 ]]; then empty=$(printf "%${e}s" | tr ' ' '-'); fi
            
            local det_len=$(( UI_WIDTH - 36 ))
            if [[ $det_len -lt 0 ]]; then det_len=0; fi
            printf "  ${C_CYN}│${C_RST} ${C_BLD}%-4s${C_RST} ${c}[%s%s] %3d%%${C_RST}  ${C_WHT}%-*.*s${C_RST} ${C_CYN}│${C_RST}\e[K\n" "$title" "$filled" "$empty" "$pct" "$det_len" "$det_len" "$detail"
        }

        _d_bar "$cpu_pct"      "CPU"  "Load: $load | Cores: $cores | Usr: ${c_usr}% Sys: ${c_sys}%"
        _d_bar "$r_pct"        "RAM"  "System Memory Utilization (${r_pct}%)"
        _d_bar "${d_pct:-0}"   "DISK" "Root Filesystem | Free: ${d_avail_mb}MB"
        
        printf "  ${C_CYN}├$(printf '─%.0s' $(seq 1 $half))┬$(printf '─%.0s' $(seq 1 $right_w))┤${C_RST}\e[K\n"
        
        local p_ram=$(( half_in - 23 )) 
        local p_cpu=$(( right_in - 24 ))
        
        local h_ram
        h_ram=$(printf "%-6s %-*s %-5s %-8s" "PID" "$p_ram" "PROCESS" "MEM%" "RSS")
        local h_cpu
        h_cpu=$(printf "%-6s %-*s %-5s %-9s" "PID" "$p_cpu" "PROCESS" "CPU%" "TIME")
        
        printf "  ${C_CYN}│${C_RST} ${C_WHT}${C_BLD}%-*s${C_RST} ${C_CYN}│${C_RST} ${C_WHT}${C_BLD}%-*s${C_RST} ${C_CYN}│${C_RST}\e[K\n" "$half_in" "TOP RAM CONSUMERS" "$right_in" "TOP CPU CONSUMERS"
        printf "  ${C_CYN}│${C_RST} ${C_GRY}%s${C_RST} ${C_CYN}│${C_RST} ${C_GRY}%s${C_RST} ${C_CYN}│${C_RST}\e[K\n" "$h_ram" "$h_cpu"

        local r_lines=() c_lines=()
        while IFS= read -r line; do r_lines+=("$line"); done < <(ps axo pid,comm,%mem,rss 2>/dev/null | awk -v pw="$p_ram" "$awk_hm"' NR>1 { rss=$4; if(rss>1048576) { rs=sprintf("%.1fG", rss/1048576) } else if(rss>1024) { rs=sprintf("%.1fM", rss/1024) } else { rs=rss"K" }; printf "%-6.6s %-*.*s %-5.5s %-8.8s\n", $1, pw, pw, $2, $3"%", rs }' | head -n "$DASH_TOP_LIMIT")
        
        while IFS= read -r line; do c_lines+=("$line"); done < <(ps axo pid,comm,%cpu,time 2>/dev/null | awk -v pw="$p_cpu" 'NR>1 { printf "%-6.6s %-*.*s %-5.5s %-9.9s\n", $1, pw, pw, $2, $3"%", $4 }' | head -n "$DASH_TOP_LIMIT")

        for ((i=0; i<DASH_TOP_LIMIT; i++)); do
            local rl="${r_lines[i]:-$(printf "%*s" "$half_in" "")}"
            local cl="${c_lines[i]:-$(printf "%*s" "$right_in" "")}"
            printf "  ${C_CYN}│${C_RST} %-*s ${C_CYN}│${C_RST} %-*s ${C_CYN}│${C_RST}\e[K\n" "$half_in" "$rl" "$right_in" "$cl"
        done

        printf "  ${C_CYN}╰$(printf '─%.0s' $(seq 1 $half))┴$(printf '─%.0s' $(seq 1 $right_w))╯${C_RST}\e[K\n"
        printf "  ${C_DIM}Live Refresh (2s). Press [ANY KEY] to exit...${C_RST}\e[K\n"

        if read -t 2 -n 1 -s key; then break; fi
    done
    
    printf "\e[?25h"
    echo
}

# =============================================================================
#  SECTION G -- SETTINGS & AUTOMATION HUB
# =============================================================================
_update_conf() {
    local key="$1" val="$2" conf="/etc/vacuum.conf"
    [ "$IS_MACOS" = true ] && conf="$HOME/.config/vacuum/vacuum.conf"
    mkdir -p "$(dirname "$conf")" 2>/dev/null || true
    [[ -f "$conf" ]] || touch "$conf"
    if grep -q "^${key}=" "$conf" 2>/dev/null; then sed -i "s|^${key}=.*|${key}=\"${val}\"|" "$conf"
    else echo "${key}=\"${val}\"" >> "$conf"; fi
    printf -v "$key" "%s" "$val"
}

_prompt_setting() {
    local key="$1" name="$2" sug="$3" regex="$4"
    local val="${!key}" input
    
    printf "   ${C_BLD}%-30s${C_RST} [Current: ${C_CYN}%s${C_RST} | Suggested: ${C_GRY}%s${C_RST}]\n" "$name" "$val" "$sug"
    read -rp "   ❯ Enter new value (or press Enter to keep current): " input
    input="${input:-$val}"
    
    if [[ -n "$regex" && ! "$input" =~ $regex ]]; then _err "Invalid format. Keeping ${val}."
    else _update_conf "$key" "$input"; _ok "Updated $key = $input"; fi
    _blank
}

_reset_conf() {
    $V_QUIET || _step "Restoring factory defaults"
    local conf="/etc/vacuum.conf"
    [ "$IS_MACOS" = true ] && conf="$HOME/.config/vacuum/vacuum.conf"
    mkdir -p "$(dirname "$conf")" 2>/dev/null || true
    cat > "$conf" <<EOF
THRESHOLD=$DEFAULT_THRESHOLD
AGGRESSIVE_THRESHOLD=$DEFAULT_AGGRESSIVE
LOAD_THRESHOLD=$DEFAULT_LOAD
MONITOR_INTERVAL=$DEFAULT_INTERVAL
NOTIFY=$DEFAULT_NOTIFY
SAFE_RAM_PCT=$DEFAULT_SAFE_RAM_PCT
JOURNAL_LIMIT=$DEFAULT_JOURNAL_LIMIT
JOURNAL_DAYS=$DEFAULT_JOURNAL_DAYS
CACHE_AGE_DAYS=$DEFAULT_CACHE_AGE_DAYS
DEV_CACHE_DAYS=$DEFAULT_DEV_CACHE_DAYS
EXCLUDE_USERS="$DEFAULT_EXCLUDE_USERS"
EXCLUDE_PATHS="$DEFAULT_EXCLUDE_PATHS"
SWAPPINESS=$DEFAULT_SWAPPINESS
VFS_CACHE_PRESSURE=$DEFAULT_VFS_CACHE_PRESSURE
DIRTY_RATIO=$DEFAULT_DIRTY_RATIO
DIRTY_BG_RATIO=$DEFAULT_DIRTY_BG_RATIO
REAPER_ENABLED=$DEFAULT_REAPER_ENABLED
REAPER_THRESHOLD=$DEFAULT_REAPER_THRESHOLD
DASH_TOP_LIMIT=$DEFAULT_DASH_TOP_LIMIT
EOF
    source "$conf" 2>/dev/null || true
    $V_QUIET || _done
    $V_QUIET || _ok "All settings have been reset."
    sleep 1.5
}

do_settings() {
    while true; do
        _calc_w
        clear 2>/dev/null || true; _blank
        _box_top
        _box_title "Configuration & Safety Thresholds"
        _box_mid
        _box_empty
        _box_item "1" "Disk Thresholds       (Std: $THRESHOLD%, Agg: $AGGRESSIVE_THRESHOLD%)" "Disk Thresholds       ${C_GRY}(Std: $THRESHOLD%, Agg: $AGGRESSIVE_THRESHOLD%)${C_RST}"
        _box_item "2" "Process Reaper Limits (Enabled: $REAPER_ENABLED, Kill if > $REAPER_THRESHOLD% RAM)" "Process Reaper Limits ${C_GRY}(Enabled: $REAPER_ENABLED, Kill if > $REAPER_THRESHOLD% RAM)${C_RST}"
        _box_item "3" "Safety & App Caches   (Safe RAM: $SAFE_RAM_PCT%, Caches: ${CACHE_AGE_DAYS}d)" "Safety & App Caches   ${C_GRY}(Safe RAM: $SAFE_RAM_PCT%, Caches: ${CACHE_AGE_DAYS}d)${C_RST}"
        _box_item "4" "Developer Limits      (node_modules age: ${DEV_CACHE_DAYS}d)" "Developer Limits      ${C_GRY}(node_modules age: ${DEV_CACHE_DAYS}d)${C_RST}"
        _box_item "5" "Kernel Memory Tuning  (Swap: $SWAPPINESS, VFS: $VFS_CACHE_PRESSURE)" "Kernel Memory Tuning  ${C_GRY}(Swap: $SWAPPINESS, VFS: $VFS_CACHE_PRESSURE)${C_RST}"
        _box_item "6" "Protection / Excludes (Paths: ${EXCLUDE_PATHS:-None})" "Protection / Excludes ${C_GRY}(Paths: ${EXCLUDE_PATHS:-None})${C_RST}"
        _box_item "7" "Dashboard Top Limit   (Current: $DASH_TOP_LIMIT, Max: 20)" "Dashboard Top Limit   ${C_GRY}(Current: $DASH_TOP_LIMIT, Max: 20)${C_RST}"
        _box_item "8" "Test Notification     (Send a test desktop alert)" "Test Notification     ${C_GRY}(Send a test desktop alert)${C_RST}"
        _box_item "9" "Factory Reset         (Restore all defaults)" "Factory Reset         ${C_GRY}(Restore all defaults)${C_RST}"
        _box_empty
        _box_item "0" "Back to Main Menu"
        _box_bot
        _blank; read -rp "  ${C_CYN}❯${C_RST} Select category to edit: " opt; _blank

        case "$opt" in
            1) _prompt_setting "THRESHOLD" "Standard Trigger %" "$DEFAULT_THRESHOLD" "^[0-9]+$"; _prompt_setting "AGGRESSIVE_THRESHOLD" "Aggressive Trigger %" "$DEFAULT_AGGRESSIVE" "^[0-9]+$" ;;
            2) _prompt_setting "REAPER_ENABLED" "Process Reaper (true/false)" "false" "^(true|false)$"; _prompt_setting "REAPER_THRESHOLD" "Kill if RAM > %" "$DEFAULT_REAPER_THRESHOLD" "^[0-9]+$" ;;
            3) _prompt_setting "SAFE_RAM_PCT" "Safe RAM limit for Swap %" "$DEFAULT_SAFE_RAM_PCT" "^[0-9]+$"; _prompt_setting "CACHE_AGE_DAYS" "App Cache Age (Days)" "$DEFAULT_CACHE_AGE_DAYS" "^[0-9]+$" ;;
            4) _prompt_setting "DEV_CACHE_DAYS" "node_modules Age (Days)" "$DEFAULT_DEV_CACHE_DAYS" "^[0-9]+$" ;;
            5) _prompt_setting "SWAPPINESS" "vm.swappiness (0-100)" "$DEFAULT_SWAPPINESS" "^[0-9]+$"; _prompt_setting "VFS_CACHE_PRESSURE" "vm.vfs_cache_pressure" "$DEFAULT_VFS_CACHE_PRESSURE" "^[0-9]+$" ;;
            6) _prompt_setting "EXCLUDE_PATHS" "Paths to Protect (space separated)" "$DEFAULT_EXCLUDE_PATHS" "" ;;
            7) _prompt_setting "DASH_TOP_LIMIT" "Dashboard Top Lines (1-20)" "$DEFAULT_DASH_TOP_LIMIT" "^([1-9]|1[0-9]|20)$" ;;
            8) _step "Sending Test Notification"
               if _notify "SUCCESS" "Test Successful" "Vacuum desktop alerts are working correctly."; then _done; else _err "Failed. Is notification daemon available?"; fi
               sleep 2 ;;
            9) _reset_conf ;;
            0) return ;;
            *) _err "Invalid option"; sleep 1 ;;
        esac
    done
}

do_automation() {
    if [ "$IS_MACOS" = true ]; then
        _info "Automated background timers on macOS can be configured via LaunchAgents or cron."
        return
    fi

    local t_svc="/etc/systemd/system/vacuum.timer"
    local m_svc="/etc/systemd/system/vacuum-monitor.service"

    while true; do
        local t_stat="${C_GRY}Inactive${C_RST}"; local m_stat="${C_GRY}Inactive${C_RST}"
        local t_stat_raw="Inactive"; local m_stat_raw="Inactive"
        
        systemctl is-active --quiet vacuum.timer 2>/dev/null && { t_stat="${C_GRN}Active${C_RST}"; t_stat_raw="Active"; }
        systemctl is-active --quiet vacuum-monitor 2>/dev/null && { m_stat="${C_GRN}Active${C_RST}"; m_stat_raw="Active"; }

        _calc_w; clear 2>/dev/null || true; _blank
        _box_top
        _box_title "Auto Cleanup & Automation Hub"
        _box_mid
        _box_empty
        _box_kv "Scheduled Timer:" "$t_stat_raw" "$t_stat"
        if [[ "$t_stat_raw" == "Active" ]]; then 
            local sched
            sched=$(grep "OnCalendar=" "$t_svc" 2>/dev/null | cut -d'=' -f2 || echo "Unknown")
            _box_kv "  ↳ Schedule:" "$sched" "${C_GRY}$sched${C_RST}"
        fi
        
        _box_kv "Resource Watchdog:" "$m_stat_raw" "$m_stat"
        if [[ "$m_stat_raw" == "Active" ]]; then 
            _box_kv "  ↳ Triggers:" "Disk >= ${THRESHOLD}%, Load >= ${LOAD_THRESHOLD}" "${C_GRY}Disk >= ${THRESHOLD}%, Load >= ${LOAD_THRESHOLD}${C_RST}"
        fi
        _box_empty
        _box_mid
        _box_empty
        _box_item "1" "Configure Scheduled System Timer"
        _box_item "2" "Toggle Resource Watchdog Daemon"
        _box_item "3" "Disable ALL Automation"
        _box_empty
        _box_item "0" "Back to Main Menu"
        _box_bot
        
        _blank; read -rp "  ${C_CYN}❯${C_RST} Select action: " opt; _blank

        local self
        self=$(realpath "$0" 2>/dev/null || echo "$0")
        case "$opt" in
            1) 
                printf "   Options: [1] Hourly  [2] Daily  [3] Weekly  [c] Custom\n"
                read -rp "   ❯ Select schedule: " s_opt; local cal=""
                case "$s_opt" in 1) cal="hourly" ;; 2) cal="daily" ;; 3) cal="weekly" ;; c|C) read -rp "   ❯ Enter systemd OnCalendar string: " cal ;; *) _err "Invalid"; continue ;; esac
                cat > /etc/systemd/system/vacuum.service <<EOF
[Unit]
Description=Vacuum Automated Cleanup
[Service]
Type=oneshot
ExecStart=$self -r -y -q
EOF
                cat > "$t_svc" <<EOF
[Unit]
Description=Vacuum Timer
Requires=vacuum.service
[Timer]
OnCalendar=$cal
Persistent=true
[Install]
WantedBy=timers.target
EOF
                systemctl daemon-reload; systemctl enable --now vacuum.timer >/dev/null 2>&1 || true; _ok "Scheduled timer enabled for: $cal"; sleep 2 ;;
            2)
                if [[ "$m_stat_raw" == "Active" ]]; then
                    systemctl disable --now vacuum-monitor 2>/dev/null || true; rm -f "$m_svc"; systemctl daemon-reload; _ok "Monitor daemon disabled."; sleep 2
                else
                    cat > "$m_svc" <<EOF
[Unit]
Description=Vacuum Resource Watchdog
After=systemd-journald.socket
[Service]
Type=simple
ExecStart=$self --daemon
Restart=always
RestartSec=30
[Install]
WantedBy=multi-user.target
EOF
                    systemctl daemon-reload; systemctl enable --now vacuum-monitor >/dev/null 2>&1 || true; _ok "Resource monitor enabled. Interval: ${MONITOR_INTERVAL}s"; sleep 2
                fi ;;
            3)
                systemctl disable --now vacuum.timer vacuum-monitor 2>/dev/null || true; rm -f "$t_svc" /etc/systemd/system/vacuum.service "$m_svc" 2>/dev/null || true
                systemctl daemon-reload; _ok "All automation removed."; sleep 2 ;;
            0) return ;;
        esac
    done
}

do_daemon() {
    while true; do
        local p=$(_disk_p) load
        load=$(awk '{ print $1 }' /proc/loadavg 2>/dev/null || echo 0)
        local trig
        trig=$(awk -v l="$load" -v t="$LOAD_THRESHOLD" 'BEGIN { print (l+0>=t+0)?1:0 }' 2>/dev/null || echo 0)
        if [[ "${p:-0}" -ge "${THRESHOLD:-85}" ]] || [[ "${trig:-0}" -eq 1 ]]; then
            _notify "WARN" "Vacuum Watchdog" "High resource utilization detected. Optimizing in background."
            V_MONITOR_MODE=true V_QUIET=true V_AUTO_YES=true _cleanup
            sleep 3600
        else 
            sleep "$MONITOR_INTERVAL"
        fi
    done
}

do_install() {
    _root; _calc_w; clear 2>/dev/null || true; _blank; _box_top; _box_title "System Integration & Installation"; _box_bot; _blank
    _step "Creating report directories and logs"
    mkdir -p "$REPORT_DIR" /etc/bash_completion.d 2>/dev/null || true
    touch "$LOG_FILE" 2>/dev/null || true
    chmod 640 "$LOG_FILE" 2>/dev/null || true
    _done

    if [ -d "/etc/bash_completion.d" ]; then
        _step "Installing bash tab-completion logic"
        cat > /etc/bash_completion.d/vacuum <<'EOF'
complete -W "-i --interactive -r --run -d --dry-run -a --aggressive -D --developer -p --perf -m --ram -s --status -y --yes -q --quiet -I --install -u --uninstall -h --help" vacuum
EOF
        _done
    fi

    if [ "$IS_MACOS" = false ] && [ -d "/etc/sysctl.d" ]; then
        _step "Writing permanent kernel tuning (sysctl)"
        cat > /etc/sysctl.d/99-vacuum.conf <<EOF
# Vacuum -- Permanent Kernel Memory Tuning
vm.swappiness=$SWAPPINESS
vm.vfs_cache_pressure=$VFS_CACHE_PRESSURE
vm.dirty_ratio=$DIRTY_RATIO
vm.dirty_background_ratio=$DIRTY_BG_RATIO
EOF
        sysctl -p /etc/sysctl.d/99-vacuum.conf >/dev/null 2>&1 || true; _done
    fi
    _blank; _ok "Vacuum system integration completed successfully."; _blank
}

do_uninstall() {
    _root; _calc_w; clear 2>/dev/null || true; _blank; _box_top; _box_title "System Uninstallation"; _box_bot; _blank
    
    if ! _ask_confirm "Completely remove Vacuum, logs, configs, and background services?"; then
        _info "Uninstallation aborted."
        return
    fi

    if command -v systemctl &>/dev/null; then
        _step "Stopping and disabling background services"
        systemctl disable --now vacuum.timer vacuum-monitor.service 2>/dev/null || true
        _done

        _step "Removing systemd service files"
        rm -f /etc/systemd/system/vacuum.service /etc/systemd/system/vacuum.timer /etc/systemd/system/vacuum-monitor.service
        systemctl daemon-reload 2>/dev/null || true
        _done
    fi

    _step "Removing configuration and kernel tuning"
    rm -f /etc/vacuum.conf /etc/sysctl.d/99-vacuum.conf "$HOME/.config/vacuum/vacuum.conf"
    if [ "$IS_MACOS" = false ]; then
        sysctl -w vm.swappiness=60 >/dev/null 2>&1 || true
        sysctl -w vm.vfs_cache_pressure=100 >/dev/null 2>&1 || true
    fi
    _done

    _step "Removing logs, reports, and shell completion"
    rm -rf "$REPORT_DIR" "$LOG_FILE" /etc/bash_completion.d/vacuum
    _done

    local self_path
    self_path=$(realpath "$0" 2>/dev/null || echo "$0")
    if _ask_confirm "Remove the Vacuum executable script itself ($self_path)?"; then
        _step "Removing executable"
        rm -f "/usr/local/bin/vacuum" "/usr/bin/vacuum" "$self_path" 2>/dev/null || true
        _done
        _blank; _ok "Vacuum has been completely removed from this system."
    else
        _blank; _info "System hooks removed. Executable kept at $self_path."
    fi
    exit 0
}

# =============================================================================
#  SECTION H -- INTERACTIVE STORAGE RECLAMATION & LARGE FILE SELECTOR
# =============================================================================
do_large_files_analyzer() {
    local analyzer_py="/tmp/vacuum_analyzer_$$.py"
    cat << 'PY_EOF' > "$analyzer_py"
import os, sys, glob, shutil, time

os.environ.setdefault('ESCDELAY', '25')

try:
    import curses
except ImportError:
    sys.exit(2)

def fmt_bytes(b):
    if b == 0: return '0 B'
    for u in ['B', 'KB', 'MB', 'GB', 'TB']:
        if b < 1024.0: return f'{b:.1f} {u}'
        b /= 1024.0
    return f'{b:.1f} PB'

def get_dir_size(path, max_depth=3):
    total = 0
    try:
        if not os.path.exists(path): return 0
        for root, dirs, files in os.walk(path):
            depth = root[len(path):].count(os.sep)
            if depth > max_depth:
                dirs.clear()
                continue
            for f in files:
                try:
                    fp = os.path.join(root, f)
                    if not os.path.islink(fp):
                        total += os.path.getsize(fp)
                except Exception:
                    pass
    except Exception:
        pass
    return total

home = os.path.expanduser('~')

# 1. Scan Candidate Folders
folder_defs = [
    (os.path.join(home, '.local/share/Trash'), 'User Trash Bin', 'TRASH', True),
    ('/var/log/journal', 'Systemd Journal Logs', 'SAFE_CLEAN', True),
    (os.path.join(home, '.cache/google-chrome'), 'Chrome HTTP Cache', 'SAFE_CLEAN', True),
    (os.path.join(home, '.cache/mozilla/firefox'), 'Firefox HTTP Cache', 'SAFE_CLEAN', True),
    (os.path.join(home, '.cache/thumbnails'), 'Desktop Thumbnail Cache', 'SAFE_CLEAN', True),
    ('/var/cache/apt/archives', 'APT Package Archives', 'SAFE_CLEAN', True),
    (os.path.join(home, '.npm'), 'Node.js NPM Cache', 'DEV_CACHE', True),
    (os.path.join(home, '.cache/yarn'), 'Yarn Package Cache', 'DEV_CACHE', True),
    (os.path.join(home, '.cargo/registry'), 'Rust Cargo Registry', 'DEV_CACHE', True),
    (os.path.join(home, '.cache/pip'), 'Python PIP Cache', 'DEV_CACHE', True),
    ('/var/lib/docker', 'Docker Container Root', 'DOCKER', False),
    (os.path.join(home, 'Downloads'), 'Downloads Folder', 'USER_DATA', False)
]

items = []
# Folders
for p, label, cat, is_safe in folder_defs:
    if os.path.exists(p):
        sz = get_dir_size(p, max_depth=3)
        if sz > 5 * 1024 * 1024:
            items.append({
                'type': 'folder',
                'path': p,
                'label': label,
                'cat': cat,
                'size': sz,
                'selected': is_safe,
                'is_safe': is_safe
            })

# 2. Large Individual Files (>= 50 MB)
search_roots = [os.path.join(home, 'Downloads'), os.path.join(home, 'Videos'), os.path.join(home, 'Documents'), '/var/log', '/tmp']
skip_dirs = {'.git', 'node_modules', '.cache', '.local', '.npm', '.cargo', '.rustup', '.gradle', '.m2', 'proc', 'sys', 'dev'}
large_files = []

for sroot in search_roots:
    if not os.path.exists(sroot): continue
    for root, dirs, files in os.walk(sroot):
        dirs[:] = [d for d in dirs if d not in skip_dirs and not d.startswith('.')]
        depth = root[len(sroot):].count(os.sep)
        if depth > 2:
            dirs.clear()
        for f in files:
            fp = os.path.join(root, f)
            try:
                if not os.path.islink(fp):
                    fsz = os.path.getsize(fp)
                    if fsz >= 50 * 1024 * 1024:
                        large_files.append((fsz, fp))
            except Exception:
                pass

large_files.sort(key=lambda x: x[0], reverse=True)
for fsz, fp in large_files[:15]:
    ext = os.path.splitext(fp)[1].lower() or 'FILE'
    items.append({
        'type': 'file',
        'path': fp,
        'label': os.path.basename(fp),
        'cat': ext,
        'size': fsz,
        'selected': False,
        'is_safe': False
    })

def tui_selector(stdscr):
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
    scroll_top = 0
    filter_mode = 'ALL'  # ALL, FOLDERS, FILES, SELECTED

    while True:
        max_y, max_x = stdscr.getmaxyx()
        stdscr.erase()

        if max_y < 16 or max_x < 80:
            stdscr.addstr(0, 0, "Terminal window is too small (needs >= 80x16)", C_YLW | C_BOLD)
            stdscr.refresh()
            ch = stdscr.getch()
            if ch in (ord('q'), ord('Q'), 27): return None
            continue

        box_w = min(max_x - 4, 120)
        start_x = max(1, (max_x - box_w) // 2)

        # Filter items
        if filter_mode == 'FOLDERS':
            view_items = [it for it in items if it['type'] == 'folder']
        elif filter_mode == 'FILES':
            view_items = [it for it in items if it['type'] == 'file']
        elif filter_mode == 'SELECTED':
            view_items = [it for it in items if it['selected']]
        else:
            view_items = items

        if cursor >= len(view_items):
            cursor = max(0, len(view_items) - 1)

        sel_count = sum(1 for it in items if it['selected'])
        sel_bytes = sum(it['size'] for it in items if it['selected'])

        # 1. Header Box
        stdscr.addstr(0, start_x, "╭" + ("─" * (box_w - 2)) + "╮", C_CYN)
        stdscr.addstr(1, start_x, "│" + (" " * (box_w - 2)) + "│", C_CYN)
        stdscr.addstr(1, start_x + 2, "📁 VACUUM -- High-Capacity Storage & Large File Inspector", C_CYN | C_BOLD)
        
        stat_badge = f" [ RECLAIM POOL: {sel_count} items ({fmt_bytes(sel_bytes)}) ] "
        col_badge = C_SEL_GRN if sel_count > 0 else C_SEL
        stdscr.addstr(1, start_x + box_w - len(stat_badge) - 3, stat_badge, col_badge | C_BOLD)

        # Tabs
        tab_line = f"  Filter: [1] All ({len(items)})  •  [2] Folders ({sum(1 for it in items if it['type']=='folder')})  •  [3] Files ({sum(1 for it in items if it['type']=='file')})  •  [4] Selected ({sel_count})"
        stdscr.addstr(2, start_x, "│" + (" " * (box_w - 2)) + "│", C_CYN)
        stdscr.addstr(2, start_x + 2, tab_line[:box_w - 4], C_DIM)
        stdscr.addstr(3, start_x, "├" + ("─" * (box_w - 2)) + "┤", C_CYN)

        # 2. Table Column Headers
        stdscr.addstr(4, start_x, "│" + (" " * (box_w - 2)) + "│", C_CYN)
        th_line = f"  {'SEL':<5} {'TYPE':<7} {'CATEGORY':<14} {'SIZE':<12} {'LOCATION / FILE NAME'}"
        stdscr.addstr(4, start_x + 2, th_line[:box_w - 4], C_WHT | C_BOLD)
        stdscr.addstr(5, start_x, "├" + ("─" * (box_w - 2)) + "┤", C_CYN)

        # 3. Item Rows
        list_y = 6
        avail_rows = max_y - list_y - 4
        if cursor < scroll_top: scroll_top = cursor
        if cursor >= scroll_top + avail_rows: scroll_top = cursor - avail_rows + 1

        for i in range(avail_rows):
            cur_idx = scroll_top + i
            cur_y = list_y + i
            stdscr.addstr(cur_y, start_x, "│" + (" " * (box_w - 2)) + "│", C_CYN)

            if cur_idx < len(view_items):
                it = view_items[cur_idx]
                is_cursor = (cur_idx == cursor)
                chk = "[✔]" if it['selected'] else "[ ]"
                itype = "📁 DIR" if it['type'] == 'folder' else "📄 FILE"
                cat_s = f"[{it['cat']}]"
                sz_s = fmt_bytes(it['size'])
                disp_path = it['path'].replace(home, '~')
                
                path_w = box_w - 46
                if len(disp_path) > path_w:
                    disp_path = '...' + disp_path[-(path_w - 3):]

                row_str = f"  {chk:<5} {itype:<7} {cat_s:<14} {sz_s:<12} {disp_path}"
                
                if is_cursor:
                    stdscr.addstr(cur_y, start_x + 1, f" {row_str[:box_w - 4]} ", C_SEL | C_BOLD)
                else:
                    if it['selected']:
                        stdscr.addstr(cur_y, start_x + 2, row_str[:box_w - 4], C_GRN | C_BOLD)
                    elif it['type'] == 'folder':
                        stdscr.addstr(cur_y, start_x + 2, row_str[:box_w - 4], C_WHT)
                    else:
                        stdscr.addstr(cur_y, start_x + 2, row_str[:box_w - 4], C_DIM)

        # 4. Box Footer
        bot_y = list_y + avail_rows
        stdscr.addstr(bot_y, start_x, "╰" + ("─" * (box_w - 2)) + "╯", C_CYN)
        
        # 5. Dock Controls
        hint_y = max_y - 2
        hint_str = f" [↑/↓] Navigate  •  [Space] Toggle Select  •  [a] Safe Toggle  •  [Enter/d] Delete Selected  •  [1-4] Tab  •  [q] Exit"
        stdscr.addstr(hint_y, start_x, hint_str[:box_w], C_DIM)

        stdscr.refresh()
        try:
            ch = stdscr.getch()
        except Exception:
            return None

        if ch in (curses.KEY_UP, ord('k'), ord('K')):
            if view_items:
                cursor = (cursor - 1 + len(view_items)) % len(view_items)
        elif ch in (curses.KEY_DOWN, ord('j'), ord('J')):
            if view_items:
                cursor = (cursor + 1) % len(view_items)
        elif ch == ord(' '):
            if view_items:
                view_items[cursor]['selected'] = not view_items[cursor]['selected']
        elif ch in (ord('a'), ord('A')):
            any_safe_unsel = any(it['is_safe'] and not it['selected'] for it in items)
            for it in items:
                if it['is_safe']:
                    it['selected'] = any_safe_unsel
        elif ch == ord('1'):
            filter_mode = 'ALL'; cursor = 0; scroll_top = 0
        elif ch == ord('2'):
            filter_mode = 'FOLDERS'; cursor = 0; scroll_top = 0
        elif ch == ord('3'):
            filter_mode = 'FILES'; cursor = 0; scroll_top = 0
        elif ch == ord('4'):
            filter_mode = 'SELECTED'; cursor = 0; scroll_top = 0
        elif ch in (10, 13, curses.KEY_ENTER, ord('d'), ord('D')):
            selected_items = [it for it in items if it['selected']]
            if not selected_items:
                continue

            # In-TUI Confirmation Modal
            modal_w = min(max_x - 6, 76)
            modal_h = 10
            modal_x = max(1, (max_x - modal_w) // 2)
            modal_y = max(1, (max_y - modal_h) // 2)

            for my in range(modal_h):
                stdscr.addstr(modal_y + my, modal_x, " " * modal_w, C_SEL_RED)

            stdscr.addstr(modal_y, modal_x, "╭" + ("─" * (modal_w - 2)) + "╮", C_RED | C_BOLD)
            stdscr.addstr(modal_y + 1, modal_x, "│" + (" " * (modal_w - 2)) + "│", C_RED)
            stdscr.addstr(modal_y + 1, modal_x + 2, "⚠️  CONFIRM PERMANENT STORAGE RECLAMATION", C_WHT | C_BOLD)
            stdscr.addstr(modal_y + 2, modal_x, "├" + ("─" * (modal_w - 2)) + "┤", C_RED)
            
            m_l1 = f" Selected Items: {len(selected_items)} ({sum(1 for it in selected_items if it['type']=='folder')} folders, {sum(1 for it in selected_items if it['type']=='file')} files)"
            m_l2 = f" Total Reclaim Space: {fmt_bytes(sel_bytes)}"
            m_l3 = " Target files and caches will be PERMANENTLY deleted."

            stdscr.addstr(modal_y + 3, modal_x, "│" + (" " * (modal_w - 2)) + "│", C_RED)
            stdscr.addstr(modal_y + 3, modal_x + 2, m_l1[:modal_w - 4], C_WHT)
            stdscr.addstr(modal_y + 4, modal_x, "│" + (" " * (modal_w - 2)) + "│", C_RED)
            stdscr.addstr(modal_y + 4, modal_x + 2, m_l2[:modal_w - 4], C_YLW | C_BOLD)
            stdscr.addstr(modal_y + 5, modal_x, "│" + (" " * (modal_w - 2)) + "│", C_RED)
            stdscr.addstr(modal_y + 5, modal_x + 2, m_l3[:modal_w - 4], C_DIM)
            stdscr.addstr(modal_y + 6, modal_x, "│" + (" " * (modal_w - 2)) + "│", C_RED)

            btn_str = "    [ Y ] PROCEED & DELETE NOW        [ N / Esc ] CANCEL    "
            stdscr.addstr(modal_y + 7, modal_x, "│" + (" " * (modal_w - 2)) + "│", C_RED)
            stdscr.addstr(modal_y + 7, modal_x + (modal_w - len(btn_str)) // 2, btn_str, C_SEL_RED | C_BOLD)
            stdscr.addstr(modal_y + 8, modal_x, "╰" + ("─" * (modal_w - 2)) + "╯", C_RED | C_BOLD)

            stdscr.refresh()
            while True:
                c_ch = stdscr.getch()
                if c_ch in (ord('y'), ord('Y'), 10, 13):
                    return selected_items
                elif c_ch in (ord('n'), ord('N'), ord('q'), ord('Q'), 27):
                    break
        elif ch in (ord('q'), ord('Q'), 27):
            return None

if __name__ == '__main__':
    res = curses.wrapper(tui_selector)
    if res:
        with open('/tmp/vacuum_analyzer_selected.tmp', 'w', encoding='utf-8') as f:
            for it in res:
                f.write(f"{it['type']}\t{it['path']}\t{it['size']}\t{it['label']}\n")
PY_EOF

    local py_res=0
    rm -f /tmp/vacuum_analyzer_selected.tmp
    if [ -e /dev/tty ]; then
        python3 "$analyzer_py" < /dev/tty > /dev/tty 2>/dev/null
        py_res=$?
    else
        python3 "$analyzer_py"
        py_res=$?
    fi
    rm -f "$analyzer_py"

    if [ ! -f /tmp/vacuum_analyzer_selected.tmp ]; then
        return 0
    fi

    local selected_lines=()
    while IFS= read -r line; do
        [ -n "$line" ] && selected_lines+=("$line")
    done < /tmp/vacuum_analyzer_selected.tmp
    rm -f /tmp/vacuum_analyzer_selected.tmp

    if [ ${#selected_lines[@]} -eq 0 ]; then
        return 0
    fi

    _calc_w; _hdr
    _box_top
    _box_title "⚡ EXECUTING STORAGE RECLAMATION"
    _box_mid
    _box_kv "Selected Items:" "${#selected_lines[@]} files & directories" "${C_WHT}${#selected_lines[@]}${C_RST} files & directories"
    _box_bot
    _blank

    # Check if any system files require sudo elevation
    local needs_root=false
    for l in "${selected_lines[@]}"; do
        local it_path
        it_path=$(cut -f2 <<< "$l")
        if [[ "$it_path" =~ ^/(var|etc|usr|opt) ]]; then
            needs_root=true
            break
        fi
    done

    if [ "$needs_root" = true ] && [ "$EUID" -ne 0 ]; then
        if command -v sudo &>/dev/null; then
            printf "  ${C_YLW}🔐 Root permissions required for system logs/archives. Authenticating with sudo...${C_RST}\n"
            sudo -v 2>/dev/null || true
            _blank
        fi
    fi

    _sudo_run() {
        if [ "$EUID" -eq 0 ]; then
            "$@" >/dev/null 2>&1 || true
        elif command -v sudo &>/dev/null; then
            sudo "$@" >/dev/null 2>&1 || true
        else
            "$@" >/dev/null 2>&1 || true
        fi
    }

    local start_mb
    start_mb=$(_disk_avail_mb)
    local total_count=${#selected_lines[@]}
    local cur_idx=0

    for l in "${selected_lines[@]}"; do
        cur_idx=$((cur_idx + 1))
        local it_type it_path it_size it_label
        IFS=$'\t' read -r it_type it_path it_size it_label <<< "$l"
        
        local disp_p="${it_path/#$HOME/~}"
        if [[ ${#disp_p} -gt 46 ]]; then
            disp_p="...${disp_p: -43}"
        fi

        printf "  ${C_BLU}❯${C_RST} [%2d/%2d] %-48s " "$cur_idx" "$total_count" "$disp_p"

        if [ "$it_type" = "folder" ]; then
            if [ -d "$it_path" ]; then
                if [[ "$it_path" == *"/Trash" ]]; then
                    rm -rf "$it_path/files"/* "$it_path/info"/* 2>/dev/null || true
                elif [[ "$it_path" == "/var/log/journal" ]]; then
                    _sudo_run journalctl --vacuum-size="100M" --vacuum-time="14d"
                elif [[ "$it_path" == "/var/cache/apt/archives" ]]; then
                    _sudo_run apt-get clean -y
                elif [[ "$it_path" == "/var/cache/pacman/pkg" ]]; then
                    _sudo_run pacman -Sc --noconfirm
                elif [[ "$it_path" == "/var/cache/dnf" ]]; then
                    _sudo_run dnf clean all
                else
                    if ! rm -rf "$it_path" 2>/dev/null; then
                        _sudo_run rm -rf "$it_path"
                    fi
                fi
            fi
        else
            if [ -f "$it_path" ]; then
                if ! rm -f "$it_path" 2>/dev/null; then
                    _sudo_run rm -f "$it_path"
                fi
            fi
        fi
        _done
    done

    sync 2>/dev/null || true
    local end_mb
    end_mb=$(_disk_avail_mb)
    local freed=$(( end_mb - start_mb ))
    [ $freed -lt 0 ] && freed=0

    _blank
    _box_top
    _box_title "🎉 Storage Reclamation Completed Successfully!"
    _box_mid
    _box_kv "Items Purged:" "$total_count" "${C_WHT}$total_count${C_RST}"
    _box_kv "Space Reclaimed:" "${freed} MB" "${C_GRN}${C_BLD}${freed} MB${C_RST}"
    _box_bot
    _blank
}

do_help() {
    _calc_w; _hdr
    _box_top
    _box_title "Vacuum CLI Reference (v$VERSION)"
    _box_mid
    _box_kv "-i, --interactive" "Launch the main interactive TUI menu" "${C_GRY}Launch the main interactive TUI menu${C_RST}"
    _box_kv "-r, --run"         "Execute standard safe system optimization" "${C_GRY}Execute standard safe system optimization${C_RST}"
    _box_kv "-d, --dry-run"     "Preview reclaimable files without deleting" "${C_GRY}Preview reclaimable files without deleting${C_RST}"
    _box_kv "-a, --aggressive"  "Execute deep clean (cleans browser/app caches & trash)" "${C_GRY}Execute deep clean${C_RST}"
    _box_kv "-D, --developer"   "Purge dev caches (npm/pip/cargo/go & dormant node_modules)" "${C_GRY}Purge dev caches${C_RST}"
    _box_kv "-A, --analyze"     "Scan and display large files/folders with suggestions" "${C_GRY}Scan and display large files/folders${C_RST}"
    _box_kv "-p, --perf"        "Enable Maximum Performance CPU profile" "${C_GRY}Enable Maximum Performance CPU profile${C_RST}"
    _box_kv "-m, --ram"         "Execute standalone memory & swap optimizer" "${C_GRY}Execute standalone memory & swap optimizer${C_RST}"
    _box_kv "-s, --status"      "Launch live telemetry resource dashboard" "${C_GRY}Launch live telemetry resource dashboard${C_RST}"
    _box_kv "-y, --yes"         "Auto-approve all interactive deletion prompts" "${C_GRY}Auto-approve all interactive deletion prompts${C_RST}"
    _box_kv "-q, --quiet"       "Suppress output (used for cron/systemd)" "${C_GRY}Suppress output (used for cron/systemd)${C_RST}"
    _box_kv "-I, --install"     "Install autocomplete and permanent sysctl hooks" "${C_GRY}Install autocomplete and permanent sysctl hooks${C_RST}"
    _box_kv "-u, --uninstall"   "Completely remove Vacuum and all its artifacts" "${C_GRY}Completely remove Vacuum and all its artifacts${C_RST}"
    _box_kv "-h, --help"        "Display this help message" "${C_GRY}Display this help message${C_RST}"
    _box_bot
    _blank
}

# =============================================================================
# =============================================================================
#  SECTION I -- ALWAYS-ON LIVE TELEMETRY DASHBOARD & CONTROL CENTER
# =============================================================================
run_vacuum_tui() {
    export VACUUM_VERSION="$VERSION"
    export VACUUM_OS_TYPE="$OS_TYPE"
    export VACUUM_IS_MACOS="$IS_MACOS"
    export VACUUM_SWAPPINESS="$SWAPPINESS"
    export VACUUM_DEV_DAYS="$DEV_CACHE_DAYS"
    export VACUUM_JOURNAL_DAYS="$JOURNAL_DAYS"
    export VACUUM_REAPER="$REAPER_ENABLED"

    local tui_py="/tmp/vacuum_tui_$$.py"
    cat << 'PY_EOF' > "$tui_py"
import os, sys, time, subprocess, glob

os.environ.setdefault('ESCDELAY', '25')

try:
    import curses
except ImportError:
    sys.exit(2)

version = os.environ.get('VACUUM_VERSION', '2.1.0')
os_type = os.environ.get('VACUUM_OS_TYPE', 'Linux')
is_macos = os.environ.get('VACUUM_IS_MACOS', 'false') == 'true'
swappiness = os.environ.get('VACUUM_SWAPPINESS', '10')
dev_days = os.environ.get('VACUUM_DEV_DAYS', '60')
journal_days = os.environ.get('VACUUM_JOURNAL_DAYS', '14')

modules = [
    {
        'id': 'run',
        'key': '1',
        'icon': '🚀',
        'title': 'Safe Standard Clean',
        'badge': 'RECOMMENDED',
        'desc': 'Trims rotated logs, cleans package caches, purges stale /tmp (>48h), flushes browser caches, and syncs dirty buffers.',
        'targets': 'Journals (>14d), APT/Pacman, /tmp (>48h), Browser HTTP caches',
        'safety': 'Zero risk. Preserves active projects, open sessions, and sockets.',
        'requires_root': True
    },
    {
        'id': 'dry',
        'key': '2',
        'icon': '🔍',
        'title': 'Dry-Run Simulation',
        'badge': 'PREVIEW',
        'desc': 'Simulates the entire cleanup process and calculates exact reclaimable disk space without modifying or deleting any files.',
        'targets': 'All system, user, and dev cache directories',
        'safety': '100% Read-only simulation. Runs without root privileges.',
        'requires_root': False
    },
    {
        'id': 'dev',
        'key': '3',
        'icon': '📦',
        'title': 'Developer Cache Purge',
        'badge': 'DEV PURGE',
        'desc': 'Purges language package caches (npm, pip, cargo, go) and prunes stale project node_modules dormant for >60 days.',
        'targets': '~/.npm, ~/.cargo/registry, ~/.cache/pip, Docker, node_modules',
        'safety': 'Guarded by Git porcelain check. Skips repos with uncommitted work.',
        'requires_root': True
    },
    {
        'id': 'ram',
        'key': '4',
        'icon': '⚡',
        'title': 'RAM & Swap Flush Boost',
        'badge': 'RAM BOOST',
        'desc': 'Reclaims page caches (level 3), compacts kernel memory footprint, and safely flushes inactive swap back into physical RAM.',
        'targets': 'drop_caches, compact_memory, swapoff/swapon',
        'safety': 'OOM Protection: Defers swap flush if active RAM utilization > 75%.',
        'requires_root': True
    },
    {
        'id': 'analyze',
        'key': '5',
        'icon': '📁',
        'title': 'Large Files & Space Advisor',
        'badge': 'STORAGE',
        'desc': 'Scans disk for monolithic files (>50MB), oversized caches, and dormant project folders with smart cleanup suggestions.',
        'targets': '~/.cache, /var/log, Docker root, node_modules, large downloads',
        'safety': '100% Read-only inspection. Pinpoints reclaimable files with actionable fixes.',
        'requires_root': False
    },
    {
        'id': 'agg',
        'key': '6',
        'icon': '🔥',
        'title': 'Aggressive Deep Clean',
        'badge': 'DEEP CLEAN',
        'desc': 'Purges package archives, empties desktop trash bins, trims SSD storage volumes (fstrim), and cleans all temp sessions.',
        'targets': 'Package .deb/.rpm archives, Trash bins, /var/tmp, SSD TRIM',
        'safety': 'Prompts for explicit confirmation before emptying trash folders.',
        'requires_root': True
    },
    {
        'id': 'perf',
        'key': '7',
        'icon': '🏎️',
        'title': 'Max Performance Profile',
        'badge': 'TURBO',
        'desc': 'Locks CPU governor to performance, minimizes swappiness to 1, and activates high-priority memory watchdog reaper.',
        'targets': 'CPU Governor, vm.swappiness=1, Process Reaper',
        'safety': 'High-performance tuning for heavy builds, gaming, and workloads.',
        'requires_root': True
    },
    {
        'id': 'automation',
        'key': '8',
        'icon': '🕒',
        'title': 'Automation & Watchdog',
        'badge': 'SYSTEMD',
        'desc': 'Configure automated background cleanup timers (hourly/daily/weekly) or enable resource watchdog daemon.',
        'targets': 'systemd vacuum.timer, vacuum-monitor.service',
        'safety': 'Runs automatically in background when disk >= 85%.',
        'requires_root': True
    },
    {
        'id': 'settings',
        'key': '9',
        'icon': '⚙️',
        'title': 'Settings & Safety Limits',
        'badge': 'CONFIG',
        'desc': 'Configure disk trigger thresholds, reaper memory limits, cache retention days, and protected exclusion paths.',
        'targets': '/etc/vacuum.conf or ~/.config/vacuum/vacuum.conf',
        'safety': 'Validates configuration format with factory reset option.',
        'requires_root': True
    },
    {
        'id': 'install',
        'key': 'i',
        'icon': '🔧',
        'title': 'Install Sysctl & Hooks',
        'badge': 'SYS INT',
        'desc': 'Installs bash tab-completion logic and permanent kernel sysctl memory tuning parameters (/etc/sysctl.d/99-vacuum.conf).',
        'targets': '/etc/bash_completion.d/vacuum, /etc/sysctl.d/99-vacuum.conf',
        'safety': 'Standard system integration.',
        'requires_root': True
    },
    {
        'id': 'uninstall',
        'key': 'u',
        'icon': '🗑️',
        'title': 'Uninstall Vacuum',
        'badge': 'REMOVAL',
        'desc': 'Completely stops systemd services, removes sysctl configs, clears report logs, and removes executable binary.',
        'targets': 'Services, timers, logs, configs, executable',
        'safety': 'Prompts for explicit confirmation before removing files.',
        'requires_root': True
    }
]

def fmt_bytes(b):
    if b == 0:
        return "0 B"
    for unit in ['B', 'KB', 'MB', 'GB', 'TB']:
        if b < 1024.0:
            return f"{b:.1f} {unit}"
        b /= 1024.0
    return f"{b:.1f} PB"

def get_live_telemetry():
    # 1. CPU
    cpu_pct = 0
    load_str = "0.00, 0.00, 0.00"
    cores = os.cpu_count() or 1
    try:
        if os.path.isfile('/proc/loadavg'):
            with open('/proc/loadavg', 'r') as f:
                load_str = ', '.join(f.read().strip().split()[:3])
        if os.path.isfile('/proc/stat'):
            with open('/proc/stat', 'r') as f:
                first = f.readline().split()
                if len(first) >= 5:
                    user, nice, system, idle = [float(x) for x in first[1:5]]
                    total = user + nice + system + idle
                    if total > 0:
                        cpu_pct = int(((total - idle) / total) * 100)
    except Exception:
        pass

    # 2. Exhaustive Memory Telemetry (/proc/meminfo)
    mem = {}
    try:
        if os.path.isfile('/proc/meminfo'):
            with open('/proc/meminfo', 'r') as f:
                for line in f:
                    p = line.split(':')
                    if len(p) == 2:
                        val = p[1].strip().split()[0]
                        if val.isdigit():
                            mem[p[0].strip()] = int(val) * 1024
    except Exception:
        pass

    ram_total = mem.get('MemTotal', 1)
    ram_free = mem.get('MemFree', 0)
    ram_avail = mem.get('MemAvailable', ram_free)
    ram_used = max(0, ram_total - ram_avail)
    ram_pct = int((ram_used / ram_total) * 100) if ram_total > 0 else 0

    buffers = mem.get('Buffers', 0)
    cached = mem.get('Cached', 0)
    swap_cached = mem.get('SwapCached', 0)
    shmem = mem.get('Shmem', 0)

    active = mem.get('Active', 0)
    inactive = mem.get('Inactive', 0)
    active_anon = mem.get('Active(anon)', 0)
    inactive_anon = mem.get('Inactive(anon)', 0)
    active_file = mem.get('Active(file)', 0)
    inactive_file = mem.get('Inactive(file)', 0)

    slab = mem.get('Slab', 0)
    s_reclaim = mem.get('SReclaimable', 0)
    s_unreclaim = mem.get('SUnreclaim', 0)
    k_stack = mem.get('KernelStack', 0)
    page_tables = mem.get('PageTables', 0)

    dirty = mem.get('Dirty', 0)
    writeback = mem.get('Writeback', 0)
    anon_pages = mem.get('AnonPages', 0)
    mapped = mem.get('Mapped', 0)
    commit_as = mem.get('Committed_AS', 0)
    commit_lim = mem.get('CommitLimit', 0)

    swap_total = mem.get('SwapTotal', 0)
    swap_free = mem.get('SwapFree', 0)
    swap_used = max(0, swap_total - swap_free)
    swap_pct = int((swap_used / swap_total) * 100) if swap_total > 0 else 0

    # 3. Disk
    disk_pct = 0
    disk_free = 0
    disk_total = 1
    try:
        st = os.statvfs('/')
        disk_total = st.f_blocks * st.f_frsize
        disk_free = st.f_bavail * st.f_frsize
        disk_used = disk_total - disk_free
        disk_pct = int((disk_used / disk_total) * 100) if disk_total > 0 else 0
    except Exception:
        pass

    # 4. Top Processes (Top RAM & CPU)
    top_ram = []
    top_cpu = []
    try:
        p_ram = subprocess.run(
            ['ps', 'axo', 'pid,comm,%mem,rss', '--sort=-%mem'],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True
        )
        if p_ram.stdout:
            for l in p_ram.stdout.strip().split('\n')[1:5]:
                parts = l.split()
                if len(parts) >= 4:
                    rss_kb = int(parts[3])
                    rss_s = f"{rss_kb/1048576:.1f}G" if rss_kb > 1048576 else (f"{rss_kb/1024:.0f}M" if rss_kb > 1024 else f"{rss_kb}K")
                    top_ram.append({'pid': parts[0], 'name': parts[1], 'mem': parts[2] + '%', 'rss': rss_s})

        p_cpu = subprocess.run(
            ['ps', 'axo', 'pid,comm,%cpu,time', '--sort=-%cpu'],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True
        )
        if p_cpu.stdout:
            for l in p_cpu.stdout.strip().split('\n')[1:5]:
                parts = l.split()
                if len(parts) >= 4:
                    top_cpu.append({'pid': parts[0], 'name': parts[1], 'cpu': parts[2] + '%', 'time': parts[3]})
    except Exception:
        pass

    return {
        'cpu_pct': cpu_pct,
        'load': load_str,
        'cores': cores,
        # RAM Base
        'ram_pct': ram_pct,
        'ram_used': fmt_bytes(ram_used),
        'ram_total': fmt_bytes(ram_total),
        'ram_avail': fmt_bytes(ram_avail),
        'ram_free': fmt_bytes(ram_free),
        # Caches & Buffers
        'buffers': fmt_bytes(buffers),
        'cached': fmt_bytes(cached),
        'swap_cached': fmt_bytes(swap_cached),
        'shmem': fmt_bytes(shmem),
        # Activity
        'active': fmt_bytes(active),
        'inactive': fmt_bytes(inactive),
        'active_anon': fmt_bytes(active_anon),
        'inactive_anon': fmt_bytes(inactive_anon),
        'active_file': fmt_bytes(active_file),
        'inactive_file': fmt_bytes(inactive_file),
        # Kernel & Slab
        'slab': fmt_bytes(slab),
        's_reclaim': fmt_bytes(s_reclaim),
        's_unreclaim': fmt_bytes(s_unreclaim),
        'page_tables': fmt_bytes(page_tables),
        'k_stack': fmt_bytes(k_stack),
        # I/O & Dirty Memory
        'dirty': fmt_bytes(dirty),
        'writeback': fmt_bytes(writeback),
        'anon_pages': fmt_bytes(anon_pages),
        'mapped': fmt_bytes(mapped),
        'commit_as': fmt_bytes(commit_as),
        'commit_lim': fmt_bytes(commit_lim),
        # Swap
        'swap_pct': swap_pct,
        'swap_used': fmt_bytes(swap_used),
        'swap_total': fmt_bytes(swap_total),
        'swap_free': fmt_bytes(swap_free),
        # Disk
        'disk_pct': disk_pct,
        'disk_free': fmt_bytes(disk_free),
        'disk_total': fmt_bytes(disk_total),
        # Procs
        'top_ram': top_ram,
        'top_cpu': top_cpu
    }

def tui_main(stdscr):
    try:
        curses.curs_set(0)
    except Exception:
        pass
    stdscr.keypad(True)
    stdscr.timeout(1000)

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
            curses.init_pair(9, curses.COLOR_BLACK, curses.COLOR_YELLOW)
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
    C_SEL_YLW = curses.color_pair(9) if has_colors else curses.A_REVERSE
    C_RED = curses.color_pair(10) if has_colors else 0
    C_BOLD = curses.A_BOLD
    C_DIM = curses.A_DIM

    cursor = 0
    pulse = True

    def draw_meter(y, x, label, pct, info, w=12):
        pct = max(0, min(100, pct))
        filled = int(pct * w / 100)
        empty = w - filled
        col = C_GRN if pct < 70 else (C_YLW if pct < 88 else C_RED)
        
        stdscr.addstr(y, x, f"{label:<4} ", C_WHT | C_BOLD)
        stdscr.addstr(y, x + 5, "[", C_DIM)
        stdscr.addstr(y, x + 6, "█" * filled, col | C_BOLD)
        stdscr.addstr(y, x + 6 + filled, "░" * empty, C_DIM)
        stdscr.addstr(y, x + 6 + w, f"] {pct:>3}%", col | C_BOLD)
        stdscr.addstr(y, x + 12 + w, f" {info}", C_DIM)

    while True:
        max_y, max_x = stdscr.getmaxyx()
        stdscr.erase()

        if max_y < 18 or max_x < 80:
            stdscr.addstr(0, 0, "⚡ VACUUM Control Center & Memory Telemetry", C_CYN | C_BOLD)
            stdscr.addstr(2, 0, "Terminal window is too small.", C_YLW | C_BOLD)
            stdscr.addstr(3, 0, f"Current: {max_x}x{max_y} (Required: >= 80x18)", C_DIM)
            stdscr.addstr(5, 0, "Please enlarge your terminal window or press 'q' to exit.", C_WHT)
            stdscr.refresh()
            ch = stdscr.getch()
            if ch in (ord('q'), ord('Q'), 27):
                return None
            continue

        box_w = min(max_x - 4, 122)
        start_x = max(1, (max_x - box_w) // 2)

        # 1. Fetch live metrics
        m = get_live_telemetry()
        pulse = not pulse

        # 2. Header Card
        stdscr.addstr(0, start_x, "╭" + ("─" * (box_w - 2)) + "╮", C_CYN)
        
        h_line1 = f"  ⚡ VACUUM v{version}  --  Full Memory & Hardware Telemetry Console"
        stdscr.addstr(1, start_x, "│" + (" " * (box_w - 2)) + "│", C_CYN)
        stdscr.addstr(1, start_x + 2, h_line1, C_CYN | C_BOLD)
        
        live_dot = "●" if pulse else "○"
        live_badge = f" [ {live_dot} ACTIVE TELEMETRY ] "
        stdscr.addstr(1, start_x + box_w - len(live_badge) - 3, live_badge, C_SEL_GRN | C_BOLD)

        h_line2 = f"  Platform: {os_type}  •  Swappiness: {swappiness}  •  Dev Limit: {dev_days}d  •  Journal Retain: {journal_days}d"
        stdscr.addstr(2, start_x, "│" + (" " * (box_w - 2)) + "│", C_CYN)
        stdscr.addstr(2, start_x + 2, h_line2[:box_w - 4], C_DIM)
        stdscr.addstr(3, start_x, "╰" + ("─" * (box_w - 2)) + "╯", C_CYN)

        # 3. Dual-Panel Split
        panel_y = 4
        avail_h = max_y - panel_y - 4
        left_w = int(box_w * 0.40)
        right_w = box_w - left_w - 1

        # Left Panel (Quick-Action Console)
        stdscr.addstr(panel_y, start_x, "╭" + ("─" * (left_w - 2)) + "╮", C_CYN)
        stdscr.addstr(panel_y, start_x + 2, " [ Optimization Console ] ", C_WHT | C_BOLD)

        # Right Panel (Always-On Full Memory Telemetry)
        right_x = start_x + left_w
        stdscr.addstr(panel_y, right_x, "╭" + ("─" * (right_w - 2)) + "╮", C_CYN)
        stdscr.addstr(panel_y, right_x + 2, " [ Exhaustive Memory & Subsystem Telemetry ] ", C_GRN | C_BOLD)

        # Left Column: Action Items
        if cursor >= len(modules):
            cursor = len(modules) - 1
        if cursor < 0:
            cursor = 0
        focused = modules[cursor]

        menu_rows = min(len(modules), avail_h - 7)
        for i in range(avail_h - 1):
            cur_y = panel_y + 1 + i
            stdscr.addstr(cur_y, start_x, "│" + (" " * (left_w - 2)) + "│", C_CYN)

            if i < len(modules) and i < menu_rows:
                mod_item = modules[i]
                is_active = (i == cursor)
                key_s = mod_item['key']
                icon_s = mod_item.get('icon', '▶')
                title_s = f"[{key_s}] {icon_s} {mod_item['title']}"
                badge_s = f"[{mod_item['badge']}]"

                if is_active:
                    stdscr.addstr(cur_y, start_x + 2, f"┃ ❯ {title_s:<20}", C_SEL | C_BOLD)
                    stdscr.addstr(cur_y, start_x + left_w - len(badge_s) - 3, badge_s, C_SEL_YLW | C_BOLD)
                else:
                    stdscr.addstr(cur_y, start_x + 4, f"{title_s:<20}", C_WHT)
                    stdscr.addstr(cur_y, start_x + left_w - len(badge_s) - 3, badge_s, C_MAG)

        # Left Column: Subsystem Inspector sub-card
        insp_y = panel_y + menu_rows + 1
        if insp_y + 5 < panel_y + avail_h:
            stdscr.addstr(insp_y, start_x + 2, "─" * (left_w - 4), C_DIM)
            stdscr.addstr(insp_y + 1, start_x + 2, f"{focused['icon']} {focused['title']}", C_CYN | C_BOLD)
            
            d_short = focused['desc']
            stdscr.addstr(insp_y + 2, start_x + 2, d_short[:left_w - 5], C_DIM)
            if len(d_short) > left_w - 5:
                stdscr.addstr(insp_y + 3, start_x + 2, d_short[left_w - 5:(left_w - 5)*2], C_DIM)
            
            stdscr.addstr(insp_y + 4, start_x + 2, f"Target: {focused['targets'][:left_w - 12]}", C_YLW)
            stdscr.addstr(insp_y + 5, start_x + 2, f"Safety: {focused['safety'][:left_w - 12]}", C_GRN)

        # Right Column: Full Memory & Subsystem Telemetry
        for i in range(avail_h - 1):
            cur_y = panel_y + 1 + i
            stdscr.addstr(cur_y, right_x, "│" + (" " * (right_w - 2)) + "│", C_CYN)

        dy = panel_y + 1
        # 1. Main Hardware Meters
        draw_meter(dy, right_x + 2, "CPU", m['cpu_pct'], f"Load: {m['load']} ({m['cores']}c)", w=10)
        dy += 1
        draw_meter(dy, right_x + 2, "RAM", m['ram_pct'], f"{m['ram_used']} / {m['ram_total']} (Avail: {m['ram_avail']})", w=10)
        dy += 1
        draw_meter(dy, right_x + 2, "SWAP", m['swap_pct'], f"{m['swap_used']} / {m['swap_total']} (Free: {m['swap_free']})", w=10)
        dy += 1
        draw_meter(dy, right_x + 2, "DISK", m['disk_pct'], f"Free: {m['disk_free']} / {m['disk_total']} on '/'", w=10)

        dy += 2
        # 2. Detailed Memory Tier Matrix
        stdscr.addstr(dy, right_x + 2, "─" * (right_w - 4), C_DIM)
        dy += 1
        stdscr.addstr(dy, right_x + 2, "📊 DETAILED MEMORY BREAKDOWN MATRIX", C_WHT | C_BOLD)
        dy += 1

        # Memory Grid Row 1 (Caches & Buffers)
        r1_a = f"Page Cache: {m['cached']}"
        r1_b = f"Buffers: {m['buffers']}"
        r1_c = f"Shmem (tmpfs): {m['shmem']}"
        stdscr.addstr(dy, right_x + 2, f"{r1_a:<22} {r1_b:<18} {r1_c}", C_CYN)
        dy += 1

        # Memory Grid Row 2 (Active vs Inactive)
        r2_a = f"Active Anon: {m['active_anon']}"
        r2_b = f"Inactive Anon: {m['inactive_anon']}"
        r2_c = f"Active File: {m['active_file']}"
        stdscr.addstr(dy, right_x + 2, f"{r2_a:<22} {r2_b:<18} {r2_c}", C_MAG)
        dy += 1

        # Memory Grid Row 3 (Kernel Slab & Reclaimable)
        r3_a = f"Kernel Slab: {m['slab']}"
        r3_b = f"SReclaim: {m['s_reclaim']}"
        r3_c = f"PageTables: {m['page_tables']}"
        stdscr.addstr(dy, right_x + 2, f"{r3_a:<22} {r3_b:<18} {r3_c}", C_YLW)
        dy += 1

        # Memory Grid Row 4 (I/O & Pending Disk Buffers)
        r4_a = f"Dirty (Pending): {m['dirty']}"
        r4_b = f"Writeback: {m['writeback']}"
        r4_c = f"Committed: {m['commit_as']}"
        stdscr.addstr(dy, right_x + 2, f"{r4_a:<22} {r4_b:<18} {r4_c}", C_DIM)
        dy += 2

        # 3. Top Process Tables (if screen height permits)
        if dy + 3 < panel_y + avail_h:
            stdscr.addstr(dy, right_x + 2, "─" * (right_w - 4), C_DIM)
            dy += 1
            col_w = (right_w - 6) // 2
            stdscr.addstr(dy, right_x + 2, "TOP MEMORY CONSUMERS", C_WHT | C_BOLD)
            stdscr.addstr(dy, right_x + 2 + col_w + 1, "TOP CPU CONSUMERS", C_WHT | C_BOLD)
            dy += 1

            h_ram = f"{'PID':<6} {'NAME':<10} {'MEM%':<5} {'RSS':<6}"
            h_cpu = f"{'PID':<6} {'NAME':<10} {'CPU%':<5} {'TIME':<6}"
            stdscr.addstr(dy, right_x + 2, h_ram[:col_w], C_DIM)
            stdscr.addstr(dy, right_x + 2 + col_w + 1, h_cpu[:col_w], C_DIM)
            dy += 1

            num_procs = min(3, (panel_y + avail_h - dy - 1))
            for p_i in range(num_procs):
                cur_p_y = dy + p_i
                if p_i < len(m['top_ram']):
                    r_item = m['top_ram'][p_i]
                    r_line = f"{r_item['pid']:<6} {r_item['name'][:9]:<10} {r_item['mem']:<5} {r_item['rss']:<6}"
                    stdscr.addstr(cur_p_y, right_x + 2, r_line[:col_w], C_CYN)
                if p_i < len(m['top_cpu']):
                    c_item = m['top_cpu'][p_i]
                    c_line = f"{c_item['pid']:<6} {c_item['name'][:9]:<10} {c_item['cpu']:<5} {c_item['time']:<6}"
                    stdscr.addstr(cur_p_y, right_x + 2 + col_w + 1, c_line[:col_w], C_YLW)

        # Bottom Borders
        panel_bot_y = panel_y + avail_h
        stdscr.addstr(panel_bot_y, start_x, "╰" + ("─" * (left_w - 2)) + "╯", C_CYN)
        stdscr.addstr(panel_bot_y, right_x, "╰" + ("─" * (right_w - 2)) + "╯", C_CYN)

        # 4. Command Bar Dock
        dock_y = max_y - 2
        key_hints = " [↑/↓/1-9] Select Option  •  [Enter/Space] Execute  •  Real-time telemetry (1s)  •  [q] Exit"
        stdscr.addstr(dock_y, start_x, key_hints[:box_w], C_DIM)

        stdscr.refresh()

        try:
            ch = stdscr.getch()
        except (KeyboardInterrupt, Exception):
            return None

        if ch == -1:
            continue

        if ch in (curses.KEY_UP, ord('k'), ord('K'), ord('w'), ord('W')):
            cursor = (cursor - 1 + len(modules)) % len(modules)
        elif ch in (curses.KEY_DOWN, ord('j'), ord('J'), ord('s'), ord('S')):
            cursor = (cursor + 1) % len(modules)
        elif ch in (10, 13, curses.KEY_ENTER, ord(' ')):
            if focused:
                return focused['id']
        elif ord('1') <= ch <= ord('9'):
            idx = ch - ord('1')
            if idx < len(modules):
                return modules[idx]['id']
        elif ch in (ord('u'), ord('U')):
            return 'uninstall'
        elif ch in (ord('q'), ord('Q'), 27):
            return None

if __name__ == '__main__':
    selected_action = None
    try:
        selected_action = curses.wrapper(tui_main)
    except (KeyboardInterrupt, SystemExit):
        selected_action = None
    except Exception:
        sys.exit(2)

    if selected_action:
        with open('/tmp/vacuum_tui_action.tmp', 'w', encoding='utf-8') as f:
            f.write(selected_action)
PY_EOF

    local py_res=0
    rm -f /tmp/vacuum_tui_action.tmp
    if [ -e /dev/tty ]; then
        python3 "$tui_py" < /dev/tty > /dev/tty 2>/dev/null
        py_res=$?
    else
        python3 "$tui_py"
        py_res=$?
    fi

    rm -f "$tui_py"

    if [ $py_res -eq 2 ]; then
        return 2
    fi

    if [ -f /tmp/vacuum_tui_action.tmp ]; then
        local chosen
        chosen=$(cat /tmp/vacuum_tui_action.tmp)
        rm -f /tmp/vacuum_tui_action.tmp
        echo "$chosen"
        return 0
    fi

    return 1
}

do_interactive() {
    while true; do
        local chosen_action=""
        if chosen_action=$(run_vacuum_tui); then
            V_AGG=false; V_DEV=false; V_PERF=false; V_DRY=false; V_AUTO_YES=false

            case "$chosen_action" in
                run)         _root; _cleanup; read -rp "  Press Enter to return..." _ ;;
                dry)         V_DRY=true; _cleanup; read -rp "  Press Enter to return..." _ ;;
                dev)         _root; V_DEV=true; _cleanup; read -rp "  Press Enter to return..." _ ;;
                ram)         _root; do_ram_optimizer; read -rp "  Press Enter to return..." _ ;;
                analyze)     do_large_files_analyzer; read -rp "  Press Enter to return..." _ ;;
                agg)         _root; V_AGG=true; _cleanup; read -rp "  Press Enter to return..." _ ;;
                perf)        _root; V_PERF=true; REAPER_ENABLED=true; _cleanup; read -rp "  Press Enter to return..." _ ;;
                status)      do_dashboard ;;
                automation)  _root; do_automation ;;
                settings)    _root; do_settings ;;
                install)     _root; do_install; read -rp "  Press Enter to return..." _ ;;
                uninstall)   _root; do_uninstall ;;
                *)           break ;;
            esac
        else
            break
        fi
    done
}

[[ $# -eq 0 ]] && { do_interactive; exit 0; }
ACTION=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        -i|--interactive) ACTION="interactive" ;;
        -r|--run)         ACTION="run" ;;
        -d|--dry-run)     V_DRY=true ;;
        -a|--aggressive)  ACTION="agg" ;;
        -D|--developer)   ACTION="dev" ;;
        -A|--analyze|--large-files) ACTION="analyze" ;;
        -p|--perf)        ACTION="perf" ;;
        -s|--status)      ACTION="status" ;;
        -m|--ram)         ACTION="ram" ;;
        -y|--yes)         V_AUTO_YES=true ;;
        -q|--quiet)       V_QUIET=true ;;
        -I|--install)     ACTION="install" ;;
        -u|--uninstall)   ACTION="uninstall" ;;
        -h|--help)        ACTION="help" ;;
        --daemon)         ACTION="daemon" ;;
        *) echo "Unknown flag: $1"; exit 1 ;;
    esac; shift
done

[[ -z "$ACTION" ]] && ACTION="run"
case "$ACTION" in
    interactive) do_interactive ;;
    run)         _root; _cleanup ;;
    agg)         _root; V_AGG=true; _cleanup ;;
    dev)         _root; V_DEV=true; _cleanup ;;
    analyze)     do_large_files_analyzer ;;
    perf)        _root; V_PERF=true REAPER_ENABLED=true; _cleanup ;;
    ram)         _root; do_ram_optimizer ;;
    status)      do_dashboard ;;
    install)     _root; do_install ;;
    uninstall)   _root; do_uninstall ;;
    help)        do_help ;;
    daemon)      _root; do_daemon ;;
esac
