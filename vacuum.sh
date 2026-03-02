#!/usr/bin/env bash
# =============================================================================
# VACUUM -- Advanced Optimizer, Responsive TUI & Dynamic Dashboard
# =============================================================================
set -euo pipefail

# =============================================================================
#  SECTION A -- DEFAULTS & CONFIGURATION
# =============================================================================
DEFAULT_THRESHOLD=85
DEFAULT_AGGRESSIVE=95
DEFAULT_LOAD=4.0
DEFAULT_INTERVAL=60
DEFAULT_NOTIFY=true

DEFAULT_SAFE_RAM_PCT=75
DEFAULT_JOURNAL_LIMIT="100M"
DEFAULT_JOURNAL_DAYS=14
DEFAULT_CACHE_AGE_DAYS=30
DEFAULT_DEV_CACHE_DAYS=30
DEFAULT_EXCLUDE_USERS="root"
DEFAULT_EXCLUDE_PATHS="" 

DEFAULT_SWAPPINESS=10
DEFAULT_VFS_CACHE_PRESSURE=50
DEFAULT_DIRTY_RATIO=10
DEFAULT_DIRTY_BG_RATIO=5

DEFAULT_REAPER_ENABLED=false
DEFAULT_REAPER_THRESHOLD=20 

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

[[ -f /etc/vacuum.conf ]] && source /etc/vacuum.conf || true

V_AGG=false; V_DEV=false; V_PERF=false; V_QUIET=false; V_DRY=false; V_MONITOR_MODE=false; V_AUTO_YES=false

# =============================================================================
#  SECTION B -- RESPONSIVE TUI ENGINE
# =============================================================================
if [[ -t 1 ]] && tput colors &>/dev/null 2>&1; then
    C_RST=$'\e[0m';  C_BLD=$'\e[1m';  C_DIM=$'\e[2m'
    C_RED=$'\e[31m'; C_GRN=$'\e[32m'; C_YLW=$'\e[33m'; C_BLU=$'\e[34m'
    C_MAG=$'\e[35m'; C_CYN=$'\e[36m'; C_WHT=$'\e[97m'; C_GRY=$'\e[90m'; C_PRP=$'\e[38;5;135m'
else
    C_RST=''; C_BLD=''; C_DIM=''; C_RED=''; C_GRN=''; C_YLW=''; C_BLU=''; C_MAG=''; C_CYN=''; C_WHT=''; C_GRY=''; C_PRP=''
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

_box_item() {
    local num="$1"
    local raw_text="$2"
    local col_text="${3:-$raw_text}"
    local pad_len=$(( UI_WIDTH - 9 - ${#raw_text} ))
    if [[ $pad_len -lt 0 ]]; then pad_len=0; fi
    printf "  ${C_CYN}│${C_RST}  ${C_WHT}[%2s]${C_RST}  %b%*s ${C_CYN}│${C_RST}\n" "$num" "$col_text" "$pad_len" ""
}

_box_kv() {
    local key="$1"
    local raw_val="$2"
    local col_val="${3:-$raw_val}"
    local pad_len=$(( UI_WIDTH - 5 - ${#key} - ${#raw_val} ))
    if [[ $pad_len -lt 0 ]]; then pad_len=0; fi
    printf "  ${C_CYN}│${C_RST}   ${C_GRY}%s${C_RST} %b%*s ${C_CYN}│${C_RST}\n" "$key" "$col_val" "$pad_len" ""
}

_blank(){ printf "\e[K\n"; }
_hdr() { 
    _calc_w; clear; _blank
    printf "${C_CYN}${C_BLD}  [⚙] VACUUM ${C_RST}${C_CYN}-- System Optimizer & Telemetry ${C_RST}\e[K\n"
    printf "  ${C_DIM}$(printf '─%.0s' $(seq 1 $((UI_WIDTH + 2))))${C_RST}\e[K\n"; _blank
}
_section() { _blank; printf "  ${C_BLD}${C_WHT}■ %s${C_RST}\e[K\n" "$1"; printf "  ${C_DIM}$(printf '─%.0s' $(seq 1 $((UI_WIDTH + 2))))${C_RST}\e[K\n"; }
_step()    { printf "  ${C_BLU}❯${C_RST} %-52s" "$1..."; }
_done()    { printf "[ ${C_GRN}OK${C_RST} ]\e[K\n"; }
_skip()    { printf "[ ${C_GRY}SKIP${C_RST} ]\e[K\n"; }
_ok()      { printf "  ${C_GRN}✓${C_RST} %s\e[K\n" "$1"; }
_err()     { printf "  ${C_RED}✗ FAIL:${C_RST} %s\e[K\n" "$1" >&2; }
_warn()    { printf "  ${C_YLW}⚠ WARN:${C_RST} %s\e[K\n" "$1"; }
_info()    { printf "  ${C_CYN}ℹ INFO:${C_RST} %s\e[K\n" "$1"; }

_root() { [[ $EUID -eq 0 ]] || { _err "Root privileges required. Run with sudo."; exit 1; }; }
_log()  { printf "[%s][%s] %s\n" "$(date +"%F %T")" "$1" "$2" >> "$LOG_FILE" 2>/dev/null || true; }

_ask_confirm() {
    local msg="$1"
    if $V_QUIET || $V_AUTO_YES; then return 0; fi
    printf "   ${C_YLW}⚠${C_RST} %s (y/N): " "$msg"
    local ans=""
    read -r ans </dev/tty || true
    if [[ "$ans" =~ ^[Yy]$ ]]; then return 0; else return 1; fi
}

_fmt_bytes() {
    awk -v b="${1:-0}" 'BEGIN{if(b==0){print "0B";exit}; split("B KB MB GB TB PB",s," "); for(i=1;b>=1024&&i<6;i++) b/=1024; printf("%.1f%s",b,s[i])}'
}

_notify() {
    [[ "${NOTIFY:-true}" == "true" ]] || return 0
    if ! command -v notify-send &>/dev/null; then return 1; fi
    local type="$1" title="$2" body="$3" user uid dbus urgency icon
    case "$type" in
        SUCCESS) urgency="normal";   icon="emblem-default" ;;
        WARN)    urgency="critical"; icon="dialog-warning" ;;
        PERF)    urgency="normal";   icon="weather-storm" ;;
        INFO|*)  urgency="low";      icon="dialog-information" ;;
    esac
    user=$(ps -eo euser,comm 2>/dev/null | awk '$2~/^(gnome-session|ksmserver|xfce4-session|cinnamon-sessio|mate-session|startplasma-|wayland-session)/ { print $1; exit }')
    [[ -z "$user" ]] && user=$(who 2>/dev/null | awk '$2~/:[0-9]/ || $2~/tty[0-9]/ || $2~/pts\/[0-9]/ { print $1; exit }') || true
    [[ -z "$user" ]] && user=$(getent passwd 2>/dev/null | awk -F: '$3>=1000 && $3!=65534 { print $1; exit }') || true
    [[ -z "$user" ]] && return 1
    uid=$(id -u "$user" 2>/dev/null) || return 1
    dbus="unix:path=/run/user/${uid}/bus"
    local d
    for d in :0 :1 :0.0 wayland-0 ""; do
        sudo -u "$user" DISPLAY="$d" DBUS_SESSION_BUS_ADDRESS="$dbus" notify-send -u "$urgency" -i "$icon" -a "Vacuum" "$title" "$body" >/dev/null 2>&1 && return 0
    done
    return 1
}

# =============================================================================
#  SECTION C -- SYSTEM METRICS PARSERS
# =============================================================================
_disk_p() { df / --output=pcent 2>/dev/null | tail -1 | tr -dc '0-9'; }
_disk_avail_mb() { df / --output=avail -BM 2>/dev/null | tail -1 | tr -dc '0-9'; }
_ram_p()  { free 2>/dev/null | awk '/^Mem:/ { if ($2>0) printf "%d", $3*100/$2; else print 0 }'; }

# =============================================================================
#  SECTION D -- SUBSYSTEMS & REAPER
# =============================================================================
_reap_processes() {
    $V_QUIET || _step "Scanning for memory hogs (> ${REAPER_THRESHOLD}%)"
    if [[ "${REAPER_ENABLED}" != "true" && "$V_PERF" != "true" ]]; then 
        $V_QUIET || _skip; return
    fi
    local killed_any=false
    while read -r pid comm mem; do
        if [[ "$comm" =~ ^(systemd|Xorg|wayland|gnome-shell|kwin|plasma|vacuum|sshd|dbus-daemon)$ ]]; then continue; fi
        local over_limit; over_limit=$(awk -v m="$mem" -v t="$REAPER_THRESHOLD" 'BEGIN { print (m > t) ? 1 : 0 }')
        if [[ "$over_limit" -eq 1 ]]; then
            if _ask_confirm "Kill process $comm (PID: $pid) using $mem% RAM?"; then
                $V_QUIET || printf "   ${C_RED}↳ KILLED:${C_RST} %s (PID: %s)\n" "$comm" "$pid"
                _log "REAPER" "Terminated $comm (PID: $pid) for using $mem% RAM."
                kill -15 "$pid" 2>/dev/null || kill -9 "$pid" 2>/dev/null || true
                killed_any=true
            else
                $V_QUIET || printf "   ${C_GRY}↳ Skipped Process: %s${C_RST}\n" "$comm"
            fi
        fi
    done < <(ps -eo pid,comm,%mem --sort=-%mem | awk 'NR>1 {print $1, $2, $3}' | head -n 10)
    if $killed_any; then :; else $V_QUIET || _done; fi
}

_dev_cleanup() {
    $V_QUIET || _blank
    $V_QUIET || printf " ${C_BLD}${C_WHT}■ Developer & Database Artifacts${C_RST}\n"
    local find_excludes=()
    if [[ -n "${EXCLUDE_PATHS:-}" ]]; then
        for excl in $EXCLUDE_PATHS; do
            if [[ "$excl" == /* ]]; then find_excludes+=( "-path" "$excl" "-prune" "-o" )
            else find_excludes+=( "-name" "$excl" "-prune" "-o" ); fi
        done
    fi
    
    $V_QUIET || _step "Purging NPM, Yarn, pnpm, and Bun caches"
    $V_QUIET || _done
    local h u
    while IFS=: read -r u h; do
        [[ " $EXCLUDE_USERS " =~ " $u " ]] && continue || true
        local dev_caches=("$h/.npm/_cacache" "$h/.cache/yarn" "$h/.local/share/pnpm/store" "$h/.bun/install/cache" "$h/.cache/go-build" "$h/.cargo/registry/cache")
        for dc in "${dev_caches[@]}"; do
            if [[ -d "$dc" ]]; then
                local sz=$(du -sh "$dc" 2>/dev/null | cut -f1 || echo "?")
                if _ask_confirm "Remove $dc [$sz]?"; then
                    $V_QUIET || printf "   ${C_GRY}↳ Cleared: %s [%s]${C_RST}\n" "$dc" "$sz"
                    rm -rf "$dc" 2>/dev/null || true
                else
                    $V_QUIET || printf "   ${C_GRY}↳ Skipped: %s${C_RST}\n" "$dc"
                fi
            fi
        done
    done < <(getent passwd 2>/dev/null | awk -F: '$3>=1000 && $3!=65534 { print $1":"$6 }')

    local msg_str="(All)"
    if [[ "$DEV_CACHE_DAYS" -gt 0 ]]; then msg_str="(> ${DEV_CACHE_DAYS} days)"; fi
    $V_QUIET || _step "Scanning for node_modules ${msg_str}"
    
    local stale_nodes=""
    if [[ "$DEV_CACHE_DAYS" -eq 0 ]]; then
        stale_nodes=$(find /home ${find_excludes[@]+"${find_excludes[@]}"} -type d -name "node_modules" -prune -print 2>/dev/null || true)
    else
        stale_nodes=$(find /home ${find_excludes[@]+"${find_excludes[@]}"} -type d -name "node_modules" -mtime +"${DEV_CACHE_DAYS}" -prune -print 2>/dev/null || true)
    fi
    
    if [[ -n "$stale_nodes" ]]; then
        $V_QUIET || _done
        while IFS= read -r nd; do
            [[ -z "$nd" ]] && continue
            local sz=$(du -sh "$nd" 2>/dev/null | cut -f1 || echo "?")
            if _ask_confirm "Remove $nd [$sz]?"; then
                $V_QUIET || printf "   ${C_RED}↳ Nuked:${C_RST} %s ${C_GRY}[%s]${C_RST}\n" "$nd" "$sz"
                rm -rf "$nd" 2>/dev/null || true
            else
                $V_QUIET || printf "   ${C_GRY}↳ Skipped: %s${C_RST}\n" "$nd"
            fi
        done <<< "$stale_nodes"
    else
        $V_QUIET || _skip
        $V_QUIET || printf "   ${C_GRY}↳ No node_modules found matching criteria.${C_RST}\n"
    fi

    $V_QUIET || _step "Clearing PostgreSQL/MongoDB temp sockets & logs"
    local pg_socks=$(find /tmp -name ".s.PGSQL.*" -mtime +2 2>/dev/null || true)
    local mg_socks=$(find /tmp -name "mongodb-*.sock" -mtime +2 2>/dev/null || true)
    $V_QUIET || _done
    for sock in $pg_socks $mg_socks; do
        [[ -z "$sock" ]] && continue
        $V_QUIET || printf "   ${C_GRY}↳ Removed socket: %s${C_RST}\n" "$sock"
        rm -f "$sock" 2>/dev/null || true
    done
    
    $V_QUIET || _step "Pruning dangling Docker images & builder caches"
    if command -v docker &>/dev/null && systemctl is-active --quiet docker 2>/dev/null; then
        local d_out=""
        if $V_AGG; then d_out=$(docker system prune -af --volumes 2>/dev/null | grep -i "Total reclaimed space" || true)
        else d_out=$(docker system prune -f 2>/dev/null | grep -i "Total reclaimed space" || true); fi
        $V_QUIET || _done
        [[ -n "$d_out" ]] && { $V_QUIET || printf "   ${C_GRY}↳ Docker %s${C_RST}\n" "$d_out"; }
    else
        $V_QUIET || _skip
    fi
}

_do_memory_cleanup() {
    local rp st
    rp=$(_ram_p); st=$(free -m | awk '/^Swap:/ {print $2}')

    _reap_processes

    $V_QUIET || _step "Synchronising dirty buffers to disk"; sync; sync; $V_QUIET || _done
    $V_QUIET || _step "Releasing level 1, 2 & 3 caches"; echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true; $V_QUIET || _done
    $V_QUIET || _step "Compacting kernel memory footprint"; [[ -f /proc/sys/vm/compact_memory ]] && echo 1 > /proc/sys/vm/compact_memory 2>/dev/null || true; $V_QUIET || _done

    if $V_PERF; then
        $V_QUIET || _step "Setting Maximum Performance CPU Governor"
        echo "performance" | tee /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor >/dev/null 2>&1 || true
        $V_QUIET || _done
        $V_QUIET || _step "Enforcing absolute RAM usage (Swappiness=1)"
        sysctl -w vm.swappiness=1 >/dev/null 2>&1 || true; sysctl -w vm.vfs_cache_pressure=100 >/dev/null 2>&1 || true
        $V_QUIET || _done
    else
        $V_QUIET || _step "Applying sysctl memory tuning parameters"
        sysctl -w vm.swappiness="${SWAPPINESS}" >/dev/null 2>&1 || true; sysctl -w vm.vfs_cache_pressure="${VFS_CACHE_PRESSURE}" >/dev/null 2>&1 || true
        sysctl -w vm.dirty_ratio="${DIRTY_RATIO}" >/dev/null 2>&1 || true; sysctl -w vm.dirty_background_ratio="${DIRTY_BG_RATIO}" >/dev/null 2>&1 || true
        $V_QUIET || _done
    fi

    if [[ ${st:-0} -gt 0 ]]; then
        if [[ ${rp:-0} -lt ${SAFE_RAM_PCT:-75} || "$V_PERF" == "true" ]]; then
            $V_QUIET || _step "Flushing swap space to force processes to RAM"; swapoff -a 2>/dev/null && swapon -a 2>/dev/null || true; $V_QUIET || _done
        else
            $V_QUIET || _step "Swap flush deferred (RAM ${rp}% > Limit ${SAFE_RAM_PCT}%)"; $V_QUIET || _skip
        fi
    fi
}

_cleanup() {
    _calc_w
    mkdir -p "$REPORT_DIR"; touch "$LOG_FILE"; chmod 640 "$LOG_FILE"
    local d_before d_after mb_before mb_after ts dur freed r_before r_after
    d_before=$(_disk_p); mb_before=$(_disk_avail_mb); r_before=$(_ram_p); ts=$(date +%s)

    local find_excludes=()
    if [[ -n "${EXCLUDE_PATHS:-}" ]]; then
        for excl in $EXCLUDE_PATHS; do
            if [[ "$excl" == /* ]]; then find_excludes+=( "-path" "$excl" "-prune" "-o" )
            else find_excludes+=( "-name" "$excl" "-prune" "-o" ); fi
        done
    fi

    if $V_MONITOR_MODE; then
        if [[ ${d_before:-0} -lt ${THRESHOLD:-85} ]] && ! $V_AGG && ! $V_DEV && ! $V_PERF; then return 0; fi
        [[ ${d_before:-0} -ge ${AGGRESSIVE_THRESHOLD:-95} ]] && V_AGG=true || true
    fi

    local mode="Standard"
    if $V_AGG; then mode="Aggressive"; fi
    if $V_DEV; then mode="Developer"; fi
    if $V_PERF; then mode="Performance Boost"; fi
    _log INFO "Start | Mode: $mode | Disk: ${d_before}%"

    $V_QUIET || {
        _hdr
        _box_top
        _box_title "System Optimizer Initialization"
        _box_mid
        _box_kv "Profile Active:" "$mode" "${C_PRP}${mode}${C_RST}"
        _box_kv "Current Disk Usage:" "${d_before}%"
        _box_bot; _blank
    }

    $V_QUIET || _step "Vacuuming systemd journals"
    journalctl --vacuum-size="$JOURNAL_LIMIT" >/dev/null 2>&1 || true; journalctl --vacuum-time="${JOURNAL_DAYS}d" >/dev/null 2>&1 || true; $V_QUIET || _done

    $V_QUIET || _step "Clearing package manager caches & orphans"
    if command -v apt-get &>/dev/null; then 
        local apt_sz=$(du -sh /var/cache/apt/archives 2>/dev/null | cut -f1 || echo "?")
        if _ask_confirm "Remove /var/cache/apt/archives [$apt_sz]?"; then
            apt-get autoclean -y >/dev/null 2>&1 || true; apt-get autoremove --purge -y >/dev/null 2>&1 || true; apt-get clean >/dev/null 2>&1 || true
            if $V_AGG; then rm -rf /var/cache/apt/archives/*.deb 2>/dev/null || true; fi
            $V_QUIET || _done
            if $V_AGG || $V_DEV; then $V_QUIET || printf "   ${C_GRY}↳ APT Cache Purged [%s]${C_RST}\n" "$apt_sz"; fi
        else
            $V_QUIET || _skip
        fi
    elif command -v dnf &>/dev/null; then 
        dnf autoremove -y >/dev/null 2>&1 || true; dnf clean all >/dev/null 2>&1 || true; $V_QUIET || _done
    else
        $V_QUIET || _skip
    fi

    $V_QUIET || _step "Clearing /tmp and stale session remnants"
    find /tmp /var/tmp -mindepth 1 ${find_excludes[@]+"${find_excludes[@]}"} \( -name '.X*' -o -name '.ICE*' \) -prune -o -exec rm -rf '{}' + 2>/dev/null || true; $V_QUIET || _done

    $V_QUIET || _step "Clearing general application caches & trash"
    $V_QUIET || _done
    local u h
    while IFS=: read -r u h; do
        [[ " $EXCLUDE_USERS " =~ " $u " ]] && continue || true; [[ -d "$h" ]] || continue
        
        local c_dir="$h/.cache"; local t_dir="$h/.local/share/Trash"
        if [[ -d "$c_dir" ]]; then
            local c_sz=$(du -sh "$c_dir" 2>/dev/null | cut -f1 || echo "?")
            if _ask_confirm "Remove $c_dir [$c_sz]?"; then
                if $V_AGG || [[ "$CACHE_AGE_DAYS" -eq 0 ]]; then 
                    find "$c_dir" -mindepth 1 ${find_excludes[@]+"${find_excludes[@]}"} -exec rm -rf '{}' + 2>/dev/null || true
                else 
                    find "$c_dir" -mindepth 1 ${find_excludes[@]+"${find_excludes[@]}"} -atime "+${CACHE_AGE_DAYS}" -exec rm -rf '{}' + 2>/dev/null || true
                fi
                $V_QUIET || printf "   ${C_GRY}↳ Cleared Cache: %s [%s]${C_RST}\n" "$c_dir" "$c_sz"
            else
                $V_QUIET || printf "   ${C_GRY}↳ Skipped Cache: %s${C_RST}\n" "$c_dir"
            fi
        fi
        
        if $V_AGG && [[ -d "$t_dir" ]]; then
            local t_sz=$(du -sh "$t_dir" 2>/dev/null | cut -f1 || echo "?")
            if _ask_confirm "Empty $t_dir [$t_sz]?"; then
                rm -rf "$t_dir/files/"* "$t_dir/info/"* 2>/dev/null || true
                $V_QUIET || printf "   ${C_GRY}↳ Emptied Trash: %s [%s]${C_RST}\n" "$t_dir" "$t_sz"
            else
                $V_QUIET || printf "   ${C_GRY}↳ Skipped Trash: %s${C_RST}\n" "$t_dir"
            fi
        fi
    done < <(getent passwd 2>/dev/null | awk -F: '$3>=1000 && $3!=65534 { print $1":"$6 }')

    $V_QUIET || _step "Issuing TRIM to SSD storage volumes"
    command -v fstrim &>/dev/null && fstrim -av >/dev/null 2>&1 || true; $V_QUIET || _done

    if $V_DEV || $V_AGG; then _dev_cleanup; fi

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
        _blank; _ok "Vacuum execution completed."; _blank
    }

    if [[ "${NOTIFY:-true}" == "true" && "$V_DRY" == "false" ]]; then
        local payload="<b>Space Reclaimed:</b> ${freed} MB\n<b>Disk:</b> ${d_before}% ➜ ${d_after}%\n<b>RAM:</b> ${r_before}% ➜ ${r_after}%"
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
    _root; _calc_w; clear; _blank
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

    local r_tot r_use r_fre r_pct
    read -r r_tot r_use r_fre <<< $(free -m | awk '/^Mem:/ {print $2, $3, $4}')
    r_pct=0; if [[ $r_tot -gt 0 ]]; then r_pct=$(( r_use * 100 / r_tot )); fi

    _rich_bar "$r_pct" "RAM" "Used: ${r_use}MB / ${r_tot}MB | Free: ${r_fre}MB"
    _blank
    
    _do_memory_cleanup
    _blank; _ok "Memory Optimization Complete."
}

# =============================================================================
#  SECTION F -- LIVE FLICKER-FREE DASHBOARD (RESPONSIVE)
# =============================================================================
do_dashboard() {
    _root; printf "\e[?25l"; clear
    trap 'printf "\e[?25h\n"; exit 0' INT TERM QUIT

    local awk_hm='function hm(kb) { if(kb==0) return "0B"; b=kb*1024; split("B KB MB GB TB",s," "); for(i=1;b>=1024&&i<5;i++) b/=1024; return sprintf("%.1f%s",b,s[i]) }'
    local awk_hb='function hb(b) { if(b==0) return "0B"; split("B KB MB GB TB",s," "); for(i=1;b>=1024&&i<5;i++) b/=1024; return sprintf("%.1f%s",b,s[i]) }'

    while true; do
        printf "\e[H" # Move cursor to home
        
        _calc_w
        # Mathematical Split Logic
        local half=$(( (UI_WIDTH - 1) / 2 ))
        local right_w=$(( UI_WIDTH - half - 1 ))

        local half_in=$(( half - 2 ))
        local right_in=$(( right_w - 2 ))

        # UI Top
        printf "  ${C_CYN}╭$(printf '─%.0s' $(seq 1 $UI_WIDTH))╮${C_RST}\e[K\n"
        local title="VACUUM -- Live Telemetry & Resource Dashboard"
        local title_pad=$(( UI_WIDTH - ${#title} - 2 ))
        if [[ $title_pad -lt 0 ]]; then title_pad=0; fi
        printf "  ${C_CYN}│${C_RST} ${C_BLD}${C_WHT}%s${C_RST}%*s ${C_CYN}│${C_RST}\e[K\n" "$title" "$title_pad" ""
        printf "  ${C_CYN}├$(printf '─%.0s' $(seq 1 $UI_WIDTH))┤${C_RST}\e[K\n"

        # Hardware Metrics
        local c_usr="-" c_sys="-" c_idl="100" cpu_pct=0 load="?" cores=1
        if command -v top &>/dev/null; then
            local top_line=$(LC_ALL=C top -bn1 2>/dev/null | grep -i '^%Cpu' | tr ',' '.' || true)
            if [[ -n "$top_line" ]]; then
                c_usr=$(echo "$top_line" | awk '{print $2}')
                c_sys=$(echo "$top_line" | awk '{print $4}')
                c_idl=$(echo "$top_line" | awk '{print $8}')
                cpu_pct=$(awk -v idl="${c_idl:-100}" 'BEGIN { printf "%d", 100 - idl }' 2>/dev/null || echo 0)
            fi
        fi
        load=$(uptime | awk -F'load average:' '{print $2}' | xargs 2>/dev/null || echo "?")
        cores=$(nproc 2>/dev/null || echo 1)

        local r_tot r_use r_fre r_buf r_pct s_tot s_use s_fre s_pct shm_use
        read -r r_tot r_use r_fre r_buf shm_use <<< $(free -b | awk '/^Mem:/ {print $2, $3, $4, $6, $5}')
        r_pct=0; if [[ $r_tot -gt 0 ]]; then r_pct=$(( r_use * 100 / r_tot )); fi
        read -r s_tot s_use s_fre <<< $(free -b | awk '/^Swap:/ {print $2, $3, $4}')
        s_pct=0; if [[ $s_tot -gt 0 ]]; then s_pct=$(( s_use * 100 / s_tot )); fi
        
        local shm_pct=0; if [[ $r_tot -gt 0 ]]; then shm_pct=$(( shm_use * 100 / r_tot )); fi

        local d_tot d_use d_fre d_pct
        read -r d_tot d_use d_fre d_pct <<< $(df -B1 / | awk 'NR==2 {print $2, $3, $4, $5}' | tr -d '%')

        # Inner Function for drawing the wide progress bars dynamically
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

        _d_bar "$cpu_pct"      "CPU"  "Load: $load | Usr: ${c_usr}% Sys: ${c_sys}%"
        _d_bar "$r_pct"        "RAM"  "Used: $(_fmt_bytes $r_use) / $(_fmt_bytes $r_tot) | Cache: $(_fmt_bytes $r_buf)"
        _d_bar "$s_pct"        "SWAP" "Used: $(_fmt_bytes $s_use) / $(_fmt_bytes $s_tot) | Free: $(_fmt_bytes $s_fre)"
        _d_bar "$shm_pct"      "SHM"  "Used: $(_fmt_bytes $shm_use) (Shared/Tmpfs Memory)"
        _d_bar "${d_pct:-0}"   "ROM"  "Used: $(_fmt_bytes $d_use) / $(_fmt_bytes $d_tot) | Root Disk"
        
        # Process Split Header
        printf "  ${C_CYN}├$(printf '─%.0s' $(seq 1 $half))┬$(printf '─%.0s' $(seq 1 $right_w))┤${C_RST}\e[K\n"
        
        local p_ram=$(( half_in - 23 )) 
        local p_cpu=$(( right_in - 24 ))
        
        local h_ram=$(printf "%-6s %-*s %-5s %-8s" "PID" "$p_ram" "PROCESS" "MEM%" "RSS")
        local h_cpu=$(printf "%-6s %-*s %-5s %-9s" "PID" "$p_cpu" "PROCESS" "CPU%" "TIME")
        
        printf "  ${C_CYN}│${C_RST} ${C_WHT}${C_BLD}%-*s${C_RST} ${C_CYN}│${C_RST} ${C_WHT}${C_BLD}%-*s${C_RST} ${C_CYN}│${C_RST}\e[K\n" "$half_in" "TOP RAM CONSUMERS" "$right_in" "TOP CPU CONSUMERS"
        printf "  ${C_CYN}│${C_RST} ${C_GRY}%s${C_RST} ${C_CYN}│${C_RST} ${C_GRY}%s${C_RST} ${C_CYN}│${C_RST}\e[K\n" "$h_ram" "$h_cpu"

        local r_lines=() c_lines=()
        while IFS= read -r line; do r_lines+=("$line"); done < <(ps axo pid,comm,%mem,rss --sort=-%mem | awk -v pw="$p_ram" "$awk_hm"' NR>1 { rss=$4; if(rss>1048576) { rs=sprintf("%.1fG", rss/1048576) } else if(rss>1024) { rs=sprintf("%.1fM", rss/1024) } else { rs=rss"K" }; printf "%-6.6s %-*.*s %-5.5s %-8.8s\n", $1, pw, pw, $2, $3"%", rs }' | head -n "$DASH_TOP_LIMIT")
        
        while IFS= read -r line; do c_lines+=("$line"); done < <(ps axo pid,comm,%cpu,time --sort=-%cpu | awk -v pw="$p_cpu" 'NR>1 { printf "%-6.6s %-*.*s %-5.5s %-9.9s\n", $1, pw, pw, $2, $3"%", $4 }' | head -n "$DASH_TOP_LIMIT")

        for ((i=0; i<DASH_TOP_LIMIT; i++)); do
            local rl="${r_lines[i]:-$(printf "%*s" "$half_in" "")}"
            local cl="${c_lines[i]:-$(printf "%*s" "$right_in" "")}"
            printf "  ${C_CYN}│${C_RST} %-*s ${C_CYN}│${C_RST} %-*s ${C_CYN}│${C_RST}\e[K\n" "$half_in" "$rl" "$right_in" "$cl"
        done

        printf "  ${C_CYN}├$(printf '─%.0s' $(seq 1 $half))┼$(printf '─%.0s' $(seq 1 $right_w))┤${C_RST}\e[K\n"
        
        local p_swp=$(( half_in - 17 )) 
        local p_dsk=$(( right_in - 22 ))
        
        local h_swp=$(printf "%-6s %-*s %-8s" "PID" "$p_swp" "PROCESS" "SWAP")
        local h_dsk=$(printf "%-*s %-6s %-5s %-8s" "$p_dsk" "MOUNT" "DEV" "USE%" "FREE")

        printf "  ${C_CYN}│${C_RST} ${C_WHT}${C_BLD}%-*s${C_RST} ${C_CYN}│${C_RST} ${C_WHT}${C_BLD}%-*s${C_RST} ${C_CYN}│${C_RST}\e[K\n" "$half_in" "TOP SWAP CONSUMERS" "$right_in" "TOP DISK PARTITIONS (ROM)"
        printf "  ${C_CYN}│${C_RST} ${C_GRY}%s${C_RST} ${C_CYN}│${C_RST} ${C_GRY}%s${C_RST} ${C_CYN}│${C_RST}\e[K\n" "$h_swp" "$h_dsk"

        local s_lines=() d_lines=()
        while IFS= read -r line; do s_lines+=("$line"); done < <(awk '/^Name:/ {n=$2} /^VmSwap:/ {if($2>0){split(FILENAME,a,"/"); sw=$2; if(sw>1048576){ss=sprintf("%.1fG",sw/1048576)}else if(sw>1024){ss=sprintf("%.1fM",sw/1024)}else{ss=sw"K"}; printf "%010d %-6.6s %-*.*s %-8.8s\n", $2, a[3], pw, pw, n, ss}}' pw="$p_swp" /proc/[0-9]*/status 2>/dev/null | sort -nr | head -n "$DASH_TOP_LIMIT" | awk '{ $1=""; sub(/^ /, ""); print }')
        
        while IFS= read -r line; do d_lines+=("$line"); done < <(df -B1 2>/dev/null | grep '^/dev/' | awk '{ print $6, substr($1,6,6), $5, $4 }' | tr -d '%' | sort -k3 -nr | head -n "$DASH_TOP_LIMIT" | awk -v pw="$p_dsk" "$awk_hb"' { printf "%-*.*s %-6.6s %-5.5s %-8.8s\n", pw, pw, $1, $2, $3"%", hb($4) }')

        if [[ ${#s_lines[@]} -eq 0 ]]; then s_lines+=("   -   No Active Swap   - "); fi
        if [[ ${#d_lines[@]} -eq 0 ]]; then d_lines+=("   -   No Disk Data     - "); fi

        for ((i=0; i<DASH_TOP_LIMIT; i++)); do
            local sl="${s_lines[i]:-$(printf "%*s" "$half_in" "")}"
            local dl="${d_lines[i]:-$(printf "%*s" "$right_in" "")}"
            printf "  ${C_CYN}│${C_RST} %-*s ${C_CYN}│${C_RST} %-*s ${C_CYN}│${C_RST}\e[K\n" "$half_in" "$sl" "$right_in" "$dl"
        done

        printf "  ${C_CYN}╰$(printf '─%.0s' $(seq 1 $half))┴$(printf '─%.0s' $(seq 1 $right_w))╯${C_RST}\e[K\n"
        printf "  ${C_DIM}Live Refresh (2s). Swap Flush safe limit is %s%% RAM. Press [ANY KEY] to exit...${C_RST}\e[K\n" "$SAFE_RAM_PCT"

        if read -t 2 -n 1 -s key; then break; fi
    done
    
    printf "\e[?25h" # Show cursor
    echo
}

# =============================================================================
#  SECTION G -- SETTINGS & AUTOMATION HUB
# =============================================================================
_update_conf() {
    local key="$1" val="$2" conf="/etc/vacuum.conf"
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
    cat > /etc/vacuum.conf <<EOF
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
    source /etc/vacuum.conf
    $V_QUIET || _done
    $V_QUIET || _ok "All settings have been reset."
    sleep 1.5
}

do_settings() {
    while true; do
        _calc_w
        clear; _blank
        _box_top
        _box_title "Configuration & Behavior Tuning"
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
               if _notify "SUCCESS" "Test Successful" "Vacuum desktop alerts are working correctly."; then _done; else _err "Failed. Is notify-send installed?"; fi
               sleep 2 ;;
            9) _reset_conf ;;
            0) return ;;
            *) _err "Invalid option"; sleep 1 ;;
        esac
    done
}

do_automation() {
    local t_svc="/etc/systemd/system/vacuum.timer"
    local m_svc="/etc/systemd/system/vacuum-monitor.service"

    while true; do
        local t_stat="${C_GRY}Inactive${C_RST}"; local m_stat="${C_GRY}Inactive${C_RST}"
        local t_stat_raw="Inactive"; local m_stat_raw="Inactive"
        
        systemctl is-active --quiet vacuum.timer 2>/dev/null && { t_stat="${C_GRN}Active${C_RST}"; t_stat_raw="Active"; }
        systemctl is-active --quiet vacuum-monitor 2>/dev/null && { m_stat="${C_GRN}Active${C_RST}"; m_stat_raw="Active"; }

        _calc_w; clear; _blank
        _box_top
        _box_title "Auto Cleanup & Automation Hub"
        _box_mid
        _box_empty
        _box_kv "Scheduled Timer:" "$t_stat_raw" "$t_stat"
        if [[ "$t_stat_raw" == "Active" ]]; then 
            local sched; sched=$(grep "OnCalendar=" "$t_svc" 2>/dev/null | cut -d'=' -f2 || echo "Unknown")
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

        local self; self=$(realpath "$0")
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
        local p=$(_disk_p) load=$(awk '{ print $1 }' /proc/loadavg 2>/dev/null || echo 0)
        local trig=$(awk -v l="$load" -v t="$LOAD_THRESHOLD" 'BEGIN { print (l+0>=t+0)?1:0 }' 2>/dev/null || echo 0)
        if [[ "${p:-0}" -ge "${THRESHOLD:-85}" ]] || [[ "${trig:-0}" -eq 1 ]]; then
            _notify "WARN" "Vacuum Watchdog" "High utilization detected. Optimizing in background."
            V_MONITOR_MODE=true V_QUIET=true V_AUTO_YES=true _cleanup
            sleep 3600
        else sleep "$MONITOR_INTERVAL"; fi
    done
}

do_install() {
    _root; _calc_w; clear; _blank; _box_top; _box_title "System Integration & Installation"; _box_bot; _blank
    _step "Creating report directories and logs"
    mkdir -p "$REPORT_DIR" /etc/bash_completion.d; touch "$LOG_FILE"; chmod 640 "$LOG_FILE"; _done
    _step "Installing bash tab-completion logic"
    cat > /etc/bash_completion.d/vacuum <<'EOF'
complete -W "-i --interactive -r --run -a --aggressive -D --developer -p --perf -m --ram -s --status -y --yes -q --quiet -I --install -u --uninstall -h --help" vacuum
EOF
    _done
    _step "Writing permanent kernel tuning (sysctl)"
    cat > /etc/sysctl.d/99-vacuum.conf <<EOF
# Vacuum -- Permanent Kernel Memory Tuning
vm.swappiness=$SWAPPINESS
vm.vfs_cache_pressure=$VFS_CACHE_PRESSURE
vm.dirty_ratio=$DIRTY_RATIO
vm.dirty_background_ratio=$DIRTY_BG_RATIO
EOF
    sysctl -p /etc/sysctl.d/99-vacuum.conf >/dev/null 2>&1 || true; _done
    _blank; _ok "Vacuum system hooks and configuration installed successfully."; _blank
}

do_uninstall() {
    _root; _calc_w; clear; _blank; _box_top; _box_title "System Uninstallation"; _box_bot; _blank
    
    if ! _ask_confirm "Completely remove Vacuum, logs, configs, and background services?"; then
        _info "Uninstallation aborted."
        return
    fi

    _step "Stopping and disabling background services"
    systemctl disable --now vacuum.timer vacuum-monitor.service 2>/dev/null || true
    _done

    _step "Removing systemd service files"
    rm -f /etc/systemd/system/vacuum.service /etc/systemd/system/vacuum.timer /etc/systemd/system/vacuum-monitor.service
    systemctl daemon-reload
    _done

    _step "Removing configuration and kernel tuning"
    rm -f /etc/vacuum.conf /etc/sysctl.d/99-vacuum.conf
    sysctl -w vm.swappiness=60 >/dev/null 2>&1 || true
    sysctl -w vm.vfs_cache_pressure=100 >/dev/null 2>&1 || true
    sysctl -w vm.dirty_ratio=20 >/dev/null 2>&1 || true
    sysctl -w vm.dirty_background_ratio=10 >/dev/null 2>&1 || true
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

do_help() {
    _calc_w; _hdr
    _box_top
    _box_title "Vacuum CLI Reference"
    _box_mid
    _box_kv "-i, --interactive" "Launch the main TUI menu" "${C_GRY}Launch the main TUI menu${C_RST}"
    _box_kv "-r, --run"         "Execute standard system optimization" "${C_GRY}Execute standard system optimization${C_RST}"
    _box_kv "-a, --aggressive"  "Execute aggressive deep clean" "${C_GRY}Execute aggressive deep clean${C_RST}"
    _box_kv "-D, --developer"   "Execute developer artifact purge" "${C_GRY}Execute developer artifact purge${C_RST}"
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
#  SECTION I -- ROUTING & MAIN MENU
# =============================================================================
do_interactive() {
    while true; do
        _calc_w
        clear; _blank
        _box_top
        _box_title "VACUUM -- Advanced System Optimization & Telemetry"
        _box_mid
        _box_empty
        _box_item "1" "Execute Standard Optimization"
        _box_item "2" "Execute Aggressive Deep Clean"
        _box_item "3" "Execute Developer Clean (Stale Node/DB/Docker)" "Execute ${C_PRP}Developer Clean${C_RST} ${C_GRY}(Stale Node/DB/Docker)${C_RST}"
        _box_item "4" "Execute Standalone Memory Optimizer"
        _box_item "5" "Enable Maximum Performance Profile" "Enable ${C_RED}Maximum Performance${C_RST} Profile"
        _box_item "6" "Live Telemetry & Resource Dashboard"
        _box_item "7" "Auto Cleanup & Automation Hub"
        _box_item "8" "Configure Settings & Tuning"
        _box_item "9" "Install System Integration Hooks"
        _box_item "10" "Uninstall Vacuum Completely"
        _box_empty
        _box_item "0" "Exit"
        _box_bot
        
        _blank; read -rp "  ${C_CYN}❯${C_RST} Select an option: " opt; _blank

        V_AGG=false; V_DEV=false; V_PERF=false; V_AUTO_YES=false

        case "$opt" in
            1) _root; _cleanup; read -rp "  Press Enter to return..." _ ;;
            2) _root; V_AGG=true; _cleanup; read -rp "  Press Enter to return..." _ ;;
            3) _root; V_DEV=true; _cleanup; read -rp "  Press Enter to return..." _ ;;
            4) _root; do_ram_optimizer; read -rp "  Press Enter to return..." _ ;;
            5) _root; V_PERF=true; REAPER_ENABLED=true; _cleanup; read -rp "  Press Enter to return..." _ ;;
            6) do_dashboard ;;
            7) _root; do_automation ;;
            8) _root; do_settings ;;
            9) _root; do_install; read -rp "  Press Enter to return..." _ ;;
           10) _root; do_uninstall ;;
            0) echo; exit 0 ;;
            *) _err "Invalid selection"; sleep 1 ;;
        esac
    done
}

[[ $# -eq 0 ]] && { do_interactive; exit 0; }
ACTION=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        -i|--interactive) ACTION="interactive" ;;
        -r|--run)         ACTION="run" ;;
        -a|--aggressive)  ACTION="agg" ;;
        -D|--developer)   ACTION="dev" ;;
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
    perf)        _root; V_PERF=true REAPER_ENABLED=true; _cleanup ;;
    ram)         _root; do_ram_optimizer ;;
    status)      do_dashboard ;;
    install)     _root; do_install ;;
    uninstall)   _root; do_uninstall ;;
    help)        do_help ;;
    daemon)      _root; do_daemon ;;
esac
