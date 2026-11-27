#!/bin/bash
# Adminer updater — edit ADMINER_* variables below only
set -euo pipefail

# =============================================================================
# Configuration
# =============================================================================
readonly ADMINER_CLI_COMMAND_NAME=update-adminer

readonly ADMINER_INSTALL_DIRECTORY=/var/www/adminer
readonly ADMINER_CORE_PHP_FILENAME=adminer-latest.php
readonly ADMINER_WRAPPER_PHP_FILENAME=index.php
readonly ADMINER_PERMANENT_LOGIN_KEY_PATH=/etc/adminer/permanent.key
readonly ADMINER_PERMANENT_LOGIN_KEY_FILE_MODE=600

readonly ADMINER_PACKAGE_SOURCE_LATEST_BASE_URL=https://www.adminer.org
readonly ADMINER_GITHUB_RELEASES_API_URL=https://api.github.com/repos/vrana/adminer/releases
readonly ADMINER_GITHUB_RELEASES_FETCH_COUNT=20
readonly ADMINER_GITHUB_RELEASE_PACKAGE_BASE_URL=https://github.com/vrana/adminer/releases/download

readonly ADMINER_PACKAGE_BUILD_VARIANT=full
readonly ADMINER_PACKAGE_BUILD_VARIANTS=(full mysql en mysql-en)

readonly ADMINER_UI_EXTENSION_INSTALL_ENABLED=0
readonly ADMINER_UI_EXTENSION_ASSET_DOWNLOADS=(
  # "adminer-dark.css|https://example.invalid/adminer-dark.css"
)

readonly ADMINER_INSTALLED_PACKAGE_MANIFEST_FILENAME=.adminer-package-build.meta
readonly ADMINER_VERSION_INSTALL_SELECTOR=latest

readonly ADMINER_PROJECT_DOCUMENTATION_URL=https://www.adminer.org/
readonly ADMINER_HEALTHCHECK_HTTP_HOST=127.0.0.1
readonly ADMINER_PUBLIC_WEB_HTTP_HOST=localhost
readonly ADMINER_HTTP_LISTEN_PORT=8080
readonly ADMINER_SINGLE_INSTANCE_LOCK_PATH=/run/lock/update-adminer.lock

readonly ADMINER_MINIMUM_PACKAGE_SIZE_BYTES_FULL=102400
readonly ADMINER_MINIMUM_PACKAGE_SIZE_BYTES_COMPACT=80000
readonly ADMINER_PHP_PROCESS_USER=www-data
readonly ADMINER_PHP_PROCESS_GROUP=www-data
readonly ADMINER_INSTALLED_FILE_MODE=644
readonly ADMINER_STAGING_TEMP_FILENAME_PATTERN=.adminer-staging.XXXXXXXXXX.php

readonly ADMINER_LEFTOVER_FILE_GLOB_PATTERNS=(
  .adminer-staging.*
  '*.backup*'
  '*.before-*'
  index.php.compiled
)

readonly ADMINER_BOOKMARK_DATABASE_DRIVER=pgsql
readonly ADMINER_BOOKMARK_DATABASE_HOST=localhost
readonly ADMINER_BOOKMARK_DATABASE_USERNAME=postgres
readonly ADMINER_BOOKMARK_DATABASE_NAME=terotam_local
readonly ADMINER_BOOKMARK_DATABASE_SCHEMA=public

readonly ADMINER_NETWORK_CONNECT_TIMEOUT_SECONDS=12
readonly ADMINER_NETWORK_VERSION_PEEK_TIMEOUT_SECONDS=20
readonly ADMINER_NETWORK_DOWNLOAD_TIMEOUT_SECONDS=180
readonly ADMINER_NETWORK_HEALTHCHECK_TIMEOUT_SECONDS=8
readonly ADMINER_VERSION_METADATA_PEEK_BYTE_COUNT=16383
readonly ADMINER_PHP_HEADER_VALIDATION_BYTE_COUNT=4096
readonly ADMINER_LOCK_FILE_DESCRIPTOR=9
readonly ADMINER_HTTP_CONNECT_TIMEOUT_HEALTHCHECK_SECONDS=3

readonly ADMINER_INSTALL_STEP_TOTAL=5

# =============================================================================
# Derived
# =============================================================================
readonly ADMINER_SCRIPT_REALPATH="$(readlink -f "${BASH_SOURCE[0]}")"
readonly ADMINER_CORE_FILE_PATH="${ADMINER_INSTALL_DIRECTORY}/${ADMINER_CORE_PHP_FILENAME}"
readonly ADMINER_WRAPPER_FILE_PATH="${ADMINER_INSTALL_DIRECTORY}/${ADMINER_WRAPPER_PHP_FILENAME}"
readonly ADMINER_INSTALLED_PACKAGE_MANIFEST_PATH="${ADMINER_INSTALL_DIRECTORY}/${ADMINER_INSTALLED_PACKAGE_MANIFEST_FILENAME}"
readonly ADMINER_HEALTHCHECK_BASE_URL="http://${ADMINER_HEALTHCHECK_HTTP_HOST}:${ADMINER_HTTP_LISTEN_PORT}/"
readonly ADMINER_PUBLIC_WEB_BASE_URL="http://${ADMINER_PUBLIC_WEB_HTTP_HOST}:${ADMINER_HTTP_LISTEN_PORT}/"
readonly ADMINER_DEFAULT_BOOKMARK_URL="${ADMINER_PUBLIC_WEB_BASE_URL}?${ADMINER_BOOKMARK_DATABASE_DRIVER}=${ADMINER_BOOKMARK_DATABASE_HOST}&username=${ADMINER_BOOKMARK_DATABASE_USERNAME}&db=${ADMINER_BOOKMARK_DATABASE_NAME}&ns=${ADMINER_BOOKMARK_DATABASE_SCHEMA}"

# Runtime (filled during execution)
latest_adminer_version=''
target_adminer_version=''
target_package_download_url=''
selected_package_build_variant=''
selected_variant_filename_suffix=''
github_release_version_list=()
installed_adminer_version=''
installed_manifest_build_variant=''

OPTION_QUIET_OUTPUT=0
OPTION_FORCE_REINSTALL=0
OPTION_CHECK_VERSION_ONLY=0
OPTION_SUGGESTIONS_ONLY=0
OPTION_LIST_VERSIONS_ONLY=0
OPTION_LIST_PACKAGE_BUILDS_ONLY=0
OPTION_INSTALL_UI_EXTENSIONS_ONLY=0
OPTION_EXPLICIT_VERSION=''
OPTION_DOWNGRADE_RELEASE_OFFSET=''
OPTION_PACKAGE_BUILD_VARIANT=''

staging_file_paths_to_cleanup=()

# =============================================================================
# Help
# =============================================================================
print_usage_help() {
  cat <<EOF
Usage: ${ADMINER_CLI_COMMAND_NAME} [OPTIONS]

Updates ${ADMINER_CORE_FILE_PATH}
Keeps ${ADMINER_WRAPPER_PHP_FILENAME} unchanged · no backup files · sudo when needed

── Install & update ─────────────────────────────────────────────
  ${ADMINER_CLI_COMMAND_NAME}
      Install using config (ADMINER_VERSION_INSTALL_SELECTOR=${ADMINER_VERSION_INSTALL_SELECTOR},
      ADMINER_PACKAGE_BUILD_VARIANT=${ADMINER_PACKAGE_BUILD_VARIANT})

  ${ADMINER_CLI_COMMAND_NAME} -f
  ${ADMINER_CLI_COMMAND_NAME} --force
      Re-download same version/build (UI stale, corrupt file, or variant change)

── Version ─────────────────────────────────────────────────────
  ${ADMINER_CLI_COMMAND_NAME} -l
  ${ADMINER_CLI_COMMAND_NAME} --list-versions
      Show release list [0]=latest … [2]=two back; URLs for current build variant

  ${ADMINER_CLI_COMMAND_NAME} --down 0
      Latest upstream release (index 0)

  ${ADMINER_CLI_COMMAND_NAME} --down 1
      One release before latest (rollback)

  ${ADMINER_CLI_COMMAND_NAME} --down 2
      Two releases before latest

  ${ADMINER_CLI_COMMAND_NAME} --version 6.2.0
      Exact Adminer version from GitHub releases

── Package build (extension) ───────────────────────────────────
  ${ADMINER_CLI_COMMAND_NAME} --list-variants
      Explain full | mysql | en | mysql-en (PostgreSQL needs full)

  ${ADMINER_CLI_COMMAND_NAME} --variant mysql
      Install MySQL-only build (smaller; no PostgreSQL)

  ${ADMINER_CLI_COMMAND_NAME} --variant en --down 1
      Combine build variant with version/down flags

  ${ADMINER_CLI_COMMAND_NAME} --install-extensions
      Download UI files from ADMINER_UI_EXTENSION_ASSET_DOWNLOADS in config

── Check & info (no install) ───────────────────────────────────
  ${ADMINER_CLI_COMMAND_NAME} -c
  ${ADMINER_CLI_COMMAND_NAME} --check
      Exit 0 if installed matches target, 1 if install needed (cron-friendly)

  ${ADMINER_CLI_COMMAND_NAME} -t
  ${ADMINER_CLI_COMMAND_NAME} --tips
      Install plan and status only (no install); all tips in --help

  ${ADMINER_CLI_COMMAND_NAME} -q
  ${ADMINER_CLI_COMMAND_NAME} --quiet
      Minimal output (errors + short result)

  ${ADMINER_CLI_COMMAND_NAME} -h
  ${ADMINER_CLI_COMMAND_NAME} --help
      This help

── Config (edit top of script) ─────────────────────────────────
  ADMINER_VERSION_INSTALL_SELECTOR   latest | down:1 | down:2 | exact:6.1.0
  ADMINER_PACKAGE_BUILD_VARIANT        full | mysql | en | mysql-en
  ADMINER_UI_EXTENSION_ASSET_DOWNLOADS filename|url pairs

── Cron example ────────────────────────────────────────────────
  0 9 * * 1 ${ADMINER_CLI_COMMAND_NAME} -q 2>/dev/null || ${ADMINER_CLI_COMMAND_NAME} -q

── Tips ────────────────────────────────────────────────────────
  PostgreSQL bookmarks need build variant: full (not mysql / mysql-en)
  Saved login key (optional): ${ADMINER_PERMANENT_LOGIN_KEY_PATH}
  DB bookmark: ${ADMINER_DEFAULT_BOOKMARK_URL}
  After upgrade: hard-refresh browser (Ctrl+Shift+R) if UI shows old version
  Rollback one release: ${ADMINER_CLI_COMMAND_NAME} --down 1
EOF
}

# =============================================================================
# Logging
# =============================================================================
init_terminal_colors() {
  if [[ -t 1 && ${NO_COLOR:-0} != 1 ]]; then
    COLOR_BOLD=$'\033[1m' COLOR_DIM=$'\033[2m' COLOR_GREEN=$'\033[32m'
    COLOR_YELLOW=$'\033[33m' COLOR_RED=$'\033[31m' COLOR_RESET=$'\033[0m'
  else
    COLOR_BOLD= COLOR_DIM= COLOR_GREEN= COLOR_YELLOW= COLOR_RED= COLOR_RESET=
  fi
}

log_message() { (( OPTION_QUIET_OUTPUT )) || printf '%s\n' "$*" >&2; }
log_detail() { (( OPTION_QUIET_OUTPUT )) || printf '      %s%s\n' "$COLOR_DIM" "$*" >&2; }
log_success() { (( OPTION_QUIET_OUTPUT )) || printf '      %s✓%s %s\n' "$COLOR_GREEN" "$COLOR_RESET" "$*" >&2; }
log_warning() { printf '      %s!%s %s\n' "$COLOR_YELLOW" "$COLOR_RESET" "$*" >&2; }
log_fatal() { printf '%serror:%s %s\n' "$COLOR_RED" "$COLOR_RESET" "$*" >&2; exit 1; }

log_step() {
  local step_number=$1
  local step_title=$2
  (( OPTION_QUIET_OUTPUT )) && return 0
  printf '\n%s[%s/%s] %s%s\n' "$COLOR_BOLD" "$step_number" "$ADMINER_INSTALL_STEP_TOTAL" "$step_title" "$COLOR_RESET" >&2
}

log_plan_line() {
  local label=$1
  local value=$2
  log_detail "${label}: ${value}"
}

# =============================================================================
# CLI
# =============================================================================
parse_command_line_options() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -h|--help) print_usage_help; exit 0 ;;
      -q|--quiet) OPTION_QUIET_OUTPUT=1; shift ;;
      -f|--force) OPTION_FORCE_REINSTALL=1; shift ;;
      -c|--check) OPTION_CHECK_VERSION_ONLY=1; shift ;;
      -t|--tips) OPTION_SUGGESTIONS_ONLY=1; shift ;;
      -l|--list-versions) OPTION_LIST_VERSIONS_ONLY=1; shift ;;
      --list-variants) OPTION_LIST_PACKAGE_BUILDS_ONLY=1; shift ;;
      --install-extensions) OPTION_INSTALL_UI_EXTENSIONS_ONLY=1; shift ;;
      --variant)
        [[ $# -ge 2 ]] || log_fatal "--variant requires a value"
        OPTION_PACKAGE_BUILD_VARIANT=$2; shift 2 ;;
      --version)
        [[ $# -ge 2 ]] || log_fatal "--version requires a value"
        OPTION_EXPLICIT_VERSION=$2; shift 2 ;;
      --down)
        [[ $# -ge 2 && $2 =~ ^[0-9]+$ ]] || log_fatal "--down requires a non-negative integer"
        OPTION_DOWNGRADE_RELEASE_OFFSET=$2; shift 2 ;;
      *)
        printf 'error: unknown option: %s\n' "$1" >&2
        printf 'hint: %s --help\n' "$ADMINER_CLI_COMMAND_NAME" >&2
        exit 2
        ;;
    esac
  done
}

reexec_with_elevation_if_needed() {
  [[ "$(id -u)" -eq 0 ]] && return 0
  local args=()
  (( OPTION_QUIET_OUTPUT )) && args+=(-q)
  (( OPTION_FORCE_REINSTALL )) && args+=(-f)
  (( OPTION_CHECK_VERSION_ONLY )) && args+=(-c)
  (( OPTION_SUGGESTIONS_ONLY )) && args+=(-t)
  (( OPTION_LIST_VERSIONS_ONLY )) && args+=(-l)
  (( OPTION_LIST_PACKAGE_BUILDS_ONLY )) && args+=(--list-variants)
  (( OPTION_INSTALL_UI_EXTENSIONS_ONLY )) && args+=(--install-extensions)
  [[ -n $OPTION_EXPLICIT_VERSION ]] && args+=(--version "$OPTION_EXPLICIT_VERSION")
  [[ -n $OPTION_DOWNGRADE_RELEASE_OFFSET ]] && args+=(--down "$OPTION_DOWNGRADE_RELEASE_OFFSET")
  [[ -n $OPTION_PACKAGE_BUILD_VARIANT ]] && args+=(--variant "$OPTION_PACKAGE_BUILD_VARIANT")
  exec sudo "$ADMINER_SCRIPT_REALPATH" "${args[@]}"
}

# =============================================================================
# Package variant & URLs
# =============================================================================
normalize_package_build_variant() {
  local name=${1:-full}
  name=${name,,}
  [[ $name == all || $name == default ]] && name=full
  local v
  for v in "${ADMINER_PACKAGE_BUILD_VARIANTS[@]}"; do
    [[ $name == "$v" ]] && { printf '%s' "$name"; return 0; }
  done
  log_fatal "invalid variant: ${name} (use: ${ADMINER_PACKAGE_BUILD_VARIANTS[*]})"
}

apply_package_build_variant_selection() {
  if [[ -n $OPTION_PACKAGE_BUILD_VARIANT ]]; then
    selected_package_build_variant=$(normalize_package_build_variant "$OPTION_PACKAGE_BUILD_VARIANT")
  else
    selected_package_build_variant=$(normalize_package_build_variant "$ADMINER_PACKAGE_BUILD_VARIANT")
  fi
  case "$selected_package_build_variant" in
    full) selected_variant_filename_suffix='' ;;
    mysql) selected_variant_filename_suffix='-mysql' ;;
    en) selected_variant_filename_suffix='-en' ;;
    mysql-en) selected_variant_filename_suffix='-mysql-en' ;;
  esac
}

build_latest_package_url() {
  [[ -z $selected_variant_filename_suffix ]] \
    && printf '%s/latest.php' "$ADMINER_PACKAGE_SOURCE_LATEST_BASE_URL" \
    || printf '%s/latest%s.php' "$ADMINER_PACKAGE_SOURCE_LATEST_BASE_URL" "$selected_variant_filename_suffix"
}

build_github_release_package_url() {
  local version=$1
  printf '%s/v%s/adminer-%s%s.php' \
    "$ADMINER_GITHUB_RELEASE_PACKAGE_BASE_URL" "$version" "$version" "$selected_variant_filename_suffix"
}

minimum_package_bytes() {
  case "$selected_package_build_variant" in
    full|mysql) printf '%s' "$ADMINER_MINIMUM_PACKAGE_SIZE_BYTES_FULL" ;;
    *) printf '%s' "$ADMINER_MINIMUM_PACKAGE_SIZE_BYTES_COMPACT" ;;
  esac
}

# =============================================================================
# Network & files
# =============================================================================
http_download_to_file() {
  local dest=$1 url=$2
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --compressed \
      --connect-timeout "$ADMINER_NETWORK_CONNECT_TIMEOUT_SECONDS" \
      --max-time "$ADMINER_NETWORK_DOWNLOAD_TIMEOUT_SECONDS" \
      -o "$dest" "$url" \
      || log_fatal "download failed: ${url}"
  else
    wget -q -O "$dest" "$url" \
      || log_fatal "download failed: ${url}"
  fi
}

verify_package_download_url() {
  local http_status
  if ! command -v curl >/dev/null 2>&1; then
    return 0
  fi
  http_status=$(curl -fsSIL -o /dev/null -w '%{http_code}' \
    --connect-timeout "$ADMINER_NETWORK_CONNECT_TIMEOUT_SECONDS" \
    --max-time "$ADMINER_NETWORK_VERSION_PEEK_TIMEOUT_SECONDS" \
    "$target_package_download_url" 2>/dev/null) || http_status=000
  [[ $http_status == 200 || $http_status == 206 ]] \
    || log_fatal "package URL not reachable (HTTP ${http_status}): ${target_package_download_url}"
}

extract_version_from_php_file() {
  [[ -r ${1:-} ]] || return 0
  grep -m1 '@version' "$1" | sed -n 's/.*@version \([0-9.][0-9.]*\).*/\1/p'
}

human_file_size() {
  local file_path=${1:-}
  [[ -r $file_path ]] || return 0
  du -h "$file_path" 2>/dev/null | awk '{print $1}'
}

fetch_github_release_version_list() {
  [[ ${#github_release_version_list[@]} -gt 0 ]] && return 0
  local api
  api=$(curl -fsSL \
    --connect-timeout "$ADMINER_NETWORK_CONNECT_TIMEOUT_SECONDS" \
    --max-time "$ADMINER_NETWORK_VERSION_PEEK_TIMEOUT_SECONDS" \
    "${ADMINER_GITHUB_RELEASES_API_URL}?per_page=${ADMINER_GITHUB_RELEASES_FETCH_COUNT}") \
    || log_fatal "could not fetch releases"

  mapfile -t github_release_version_list < <(
    grep -oE '"tag_name": "v[0-9]+\.[0-9]+\.[0-9]+"' <<<"$api" | sed -n 's/.*"v\([0-9.]*\)".*/\1/p'
  )
  [[ ${#github_release_version_list[@]} -gt 0 ]] || log_fatal "empty release list"
  latest_adminer_version=${github_release_version_list[0]}
}

release_index_for_version() {
  local i
  for i in "${!github_release_version_list[@]}"; do
    [[ ${github_release_version_list[$i]} == "$1" ]] && { printf '%s' "$i"; return 0; }
  done
  return 1
}

resolve_install_target() {
  fetch_github_release_version_list
  apply_package_build_variant_selection

  local idx=''
  if [[ -n $OPTION_EXPLICIT_VERSION ]]; then
    target_adminer_version=$OPTION_EXPLICIT_VERSION
    idx=$(release_index_for_version "$target_adminer_version" || true)
    [[ -z $idx ]] && log_warning "version ${target_adminer_version} not in recent release list (will try URL)"
  elif [[ -n $OPTION_DOWNGRADE_RELEASE_OFFSET ]]; then
    idx=$OPTION_DOWNGRADE_RELEASE_OFFSET
    (( idx < ${#github_release_version_list[@]} )) \
      || log_fatal "--down ${idx} out of range (max $((${#github_release_version_list[@]} - 1)))"
    target_adminer_version=${github_release_version_list[$idx]}
  else
    case $ADMINER_VERSION_INSTALL_SELECTOR in
      latest|down:0) idx=0 ;;
      down:*)
        idx=${ADMINER_VERSION_INSTALL_SELECTOR#down:}
        [[ $idx =~ ^[0-9]+$ ]] || log_fatal "bad ADMINER_VERSION_INSTALL_SELECTOR"
        (( idx < ${#github_release_version_list[@]} )) || log_fatal "selector ${ADMINER_VERSION_INSTALL_SELECTOR} out of range"
        ;;
      exact:*)
        target_adminer_version=${ADMINER_VERSION_INSTALL_SELECTOR#exact:}
        idx=$(release_index_for_version "$target_adminer_version" || true)
        ;;
      *) log_fatal "invalid ADMINER_VERSION_INSTALL_SELECTOR" ;;
    esac
    [[ -z $target_adminer_version ]] && target_adminer_version=${github_release_version_list[$idx]}
  fi

  if [[ $idx == 0 && $target_adminer_version == "$latest_adminer_version" ]]; then
    target_package_download_url=$(build_latest_package_url)
  else
    target_package_download_url=$(build_github_release_package_url "$target_adminer_version")
  fi

  case "$selected_package_build_variant" in
    mysql|mysql-en)
      [[ $ADMINER_BOOKMARK_DATABASE_DRIVER != pgsql ]] && return 0
      log_warning "variant ${selected_package_build_variant} is MySQL-only — PostgreSQL bookmark will not work"
      ;;
  esac
}

# =============================================================================
# Manifest & match
# =============================================================================
load_installed_package_manifest() {
  installed_manifest_build_variant=''
  [[ -r $ADMINER_INSTALLED_PACKAGE_MANIFEST_PATH ]] || return 0
  installed_manifest_build_variant=$(sed -n '2p' "$ADMINER_INSTALLED_PACKAGE_MANIFEST_PATH")
}

write_installed_package_manifest() {
  printf '%s\n%s\n' "$1" "$2" >"$ADMINER_INSTALLED_PACKAGE_MANIFEST_PATH"
  chown "${ADMINER_PHP_PROCESS_USER}:${ADMINER_PHP_PROCESS_GROUP}" "$ADMINER_INSTALLED_PACKAGE_MANIFEST_PATH"
  chmod "$ADMINER_INSTALLED_FILE_MODE" "$ADMINER_INSTALLED_PACKAGE_MANIFEST_PATH"
}

installed_build_variant_effective=''

load_installed_build_variant_effective() {
  load_installed_package_manifest
  if [[ -n $installed_manifest_build_variant ]]; then
    installed_build_variant_effective=$installed_manifest_build_variant
  else
    installed_build_variant_effective=$(normalize_package_build_variant "$ADMINER_PACKAGE_BUILD_VARIANT")
  fi
}

# already-installed | upgrade | downgrade | reinstall | variant-changed | first-install
classify_install_outcome() {
  local from_version=${1:-}
  local to_version=$2
  local from_build=$3
  local to_build=$4
  local version_same=0 build_same=0

  [[ -z $from_version ]] && { printf '%s' 'first-install'; return; }
  [[ "$from_version" == "$to_version" ]] && version_same=1
  [[ "$from_build" == "$to_build" ]] && build_same=1

  if (( version_same && build_same )) && (( ! OPTION_FORCE_REINSTALL )); then
    printf '%s' 'already-installed'
    return
  fi
  if (( version_same && build_same )) && (( OPTION_FORCE_REINSTALL )); then
    printf '%s' 'reinstall'
    return
  fi
  if (( version_same && ! build_same )); then
    printf '%s' 'variant-changed'
    return
  fi
  if [[ "$(printf '%s\n%s\n' "$from_version" "$to_version" | sort -V | tail -1)" == "$to_version" ]]; then
    printf '%s' 'upgrade'
  else
    printf '%s' 'downgrade'
  fi
}

outcome_title_past() {
  case "$1" in
    already-installed) printf '%s' 'Already installed' ;;
    upgrade) printf '%s' 'Updated' ;;
    downgrade) printf '%s' 'Downgraded' ;;
    reinstall) printf '%s' 'Reinstalled' ;;
    variant-changed) printf '%s' 'Build updated' ;;
    first-install) printf '%s' 'Installed' ;;
    *) printf '%s' 'Done' ;;
  esac
}

outcome_title_present() {
  case "$1" in
    already-installed) printf '%s' 'already installed' ;;
    upgrade) printf '%s' 'upgrade available' ;;
    downgrade) printf '%s' 'downgrade required' ;;
    reinstall) printf '%s' 'reinstall required' ;;
    variant-changed) printf '%s' 'build change required' ;;
    first-install) printf '%s' 'install required' ;;
    *) printf '%s' 'change required' ;;
  esac
}

installed_matches_target() {
  load_installed_build_variant_effective
  [[ "$(classify_install_outcome "$installed_adminer_version" "$target_adminer_version" \
    "$installed_build_variant_effective" "$selected_package_build_variant")" == already-installed ]]
}

print_already_installed_message() {
  local outcome=already-installed
  if (( OPTION_QUIET_OUTPUT )); then
    echo "already installed: Adminer ${installed_adminer_version} (${selected_package_build_variant}) — ${ADMINER_PUBLIC_WEB_BASE_URL}"
    return
  fi
  log_message
  if [[ "${installed_adminer_version}" == "$latest_adminer_version" ]]; then
    log_message "${COLOR_GREEN}Already installed.${COLOR_RESET} Adminer ${installed_adminer_version} (${selected_package_build_variant}) matches upstream latest."
  else
    log_message "${COLOR_GREEN}Already installed.${COLOR_RESET} Adminer ${installed_adminer_version} (${selected_package_build_variant}). Upstream latest is ${latest_adminer_version}."
  fi
  log_detail "${ADMINER_PUBLIC_WEB_BASE_URL}"
}

print_change_required_message() {
  local outcome=$1
  local title
  title=$(outcome_title_present "$outcome")
  if (( OPTION_QUIET_OUTPUT )); then
    echo "${title}: ${installed_adminer_version:-none} → ${target_adminer_version} (${selected_package_build_variant})"
    return
  fi
  case "$outcome" in
    downgrade) log_warning "${title}: ${installed_adminer_version} → ${target_adminer_version} (${selected_package_build_variant})" ;;
    *) log_detail "${title}: ${installed_adminer_version:-none} → ${target_adminer_version} (${selected_package_build_variant})" ;;
  esac
}

# =============================================================================
# Install steps
# =============================================================================
acquire_single_instance_lock() {
  eval "exec ${ADMINER_LOCK_FILE_DESCRIPTOR}>\"${ADMINER_SINGLE_INSTANCE_LOCK_PATH}\""
  flock -n "$ADMINER_LOCK_FILE_DESCRIPTOR" || log_fatal "another ${ADMINER_CLI_COMMAND_NAME} is running"
}

run_step_prepare() {
  log_step 1 "Prepare"
  [[ -d $ADMINER_INSTALL_DIRECTORY ]] || log_fatal "missing ${ADMINER_INSTALL_DIRECTORY}"
  [[ -r $ADMINER_WRAPPER_FILE_PATH ]] || log_fatal "missing wrapper ${ADMINER_WRAPPER_FILE_PATH}"
  command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || log_fatal "need curl or wget"
  command -v php >/dev/null 2>&1 || log_fatal "need php CLI"

  shopt -s nullglob
  local pattern path
  for pattern in "${ADMINER_LEFTOVER_FILE_GLOB_PATTERNS[@]}"; do
    for path in "${ADMINER_INSTALL_DIRECTORY}"/$pattern; do
      rm -f -- "$path"
      log_detail "removed $(basename "$path")"
    done
  done
  shopt -u nullglob

  installed_adminer_version=$(extract_version_from_php_file "$ADMINER_CORE_FILE_PATH")
  resolve_install_target

  log_plan_line "installed" "${installed_adminer_version:-none}"
  log_plan_line "upstream latest" "$latest_adminer_version"
  log_plan_line "target version" "$target_adminer_version"
  log_plan_line "target build" "$selected_package_build_variant"
  log_plan_line "download" "$target_package_download_url"
}

run_step_compare() {
  log_step 2 "Compare target with installed"
  load_installed_build_variant_effective
  local outcome
  outcome=$(classify_install_outcome "$installed_adminer_version" "$target_adminer_version" \
    "$installed_build_variant_effective" "$selected_package_build_variant")

  case "$outcome" in
    already-installed)
      log_success "already installed — ${installed_adminer_version} (${selected_package_build_variant})"
      return 1
      ;;
    upgrade)
      log_detail "upgrade: ${installed_adminer_version} → ${target_adminer_version} (${selected_package_build_variant})"
      ;;
    downgrade)
      log_warning "downgrade: ${installed_adminer_version} → ${target_adminer_version} (${selected_package_build_variant})"
      ;;
    reinstall)
      log_detail "reinstall: ${target_adminer_version} (${selected_package_build_variant}) [same version, --force]"
      ;;
    variant-changed)
      log_detail "build change: ${installed_build_variant_effective} → ${selected_package_build_variant} (version ${target_adminer_version})"
      ;;
    first-install)
      log_detail "first install: ${target_adminer_version} (${selected_package_build_variant})"
      ;;
  esac
  return 0
}

validate_adminer_package() {
  local file=$1 size min
  min=$(minimum_package_bytes)
  [[ -s $file ]] || log_fatal "download empty"
  size=$(stat -c%s "$file")
  (( size >= min )) || log_fatal "download too small (${size} bytes)"
  head -c "$ADMINER_PHP_HEADER_VALIDATION_BYTE_COUNT" "$file" | grep -q '@version' \
    || log_fatal "not Adminer (@version missing)"
  head -c "$ADMINER_PHP_HEADER_VALIDATION_BYTE_COUNT" "$file" | grep -q 'Adminer' \
    || log_fatal "not Adminer (symbol missing)"
  php -l "$file" >/dev/null 2>&1 || log_fatal "PHP syntax check failed — ${ADMINER_CORE_FILE_PATH} untouched"
}

publish_package_atomic() {
  chown "${ADMINER_PHP_PROCESS_USER}:${ADMINER_PHP_PROCESS_GROUP}" "$1"
  chmod "$ADMINER_INSTALLED_FILE_MODE" "$1"
  mv -f -- "$1" "$ADMINER_CORE_FILE_PATH"
}

run_step_download() {
  log_step 3 "Download"
  verify_package_download_url
  local staging
  staging=$(mktemp "${ADMINER_INSTALL_DIRECTORY}/${ADMINER_STAGING_TEMP_FILENAME_PATTERN}")
  staging_file_paths_to_cleanup+=("$staging")
  http_download_to_file "$staging" "$target_package_download_url"
  local size_display
  size_display=$(human_file_size "$staging")
  log_success "downloaded ${size_display:-?}"
  printf '%s' "$staging"
}

run_step_validate_and_publish() {
  local staging=$1
  log_step 4 "Validate and publish"
  validate_adminer_package "$staging"
  local new_ver
  new_ver=$(extract_version_from_php_file "$staging")
  [[ -n $new_ver ]] || log_fatal "no version in download"
  [[ $new_ver == "$target_adminer_version" ]] || log_warning "expected ${target_adminer_version}, got ${new_ver}"
  publish_package_atomic "$staging"
  staging_file_paths_to_cleanup=()
  write_installed_package_manifest "$new_ver" "$selected_package_build_variant"
  local published_size
  published_size=$(human_file_size "$ADMINER_CORE_FILE_PATH")
  log_success "published ${new_ver} (${published_size:-?})"
  printf '%s' "$new_ver"
}

install_ui_extensions_if_enabled() {
  local entry name url dest count=0
  (( OPTION_INSTALL_UI_EXTENSIONS_ONLY || ADMINER_UI_EXTENSION_INSTALL_ENABLED )) \
    || return 0
  for entry in "${ADMINER_UI_EXTENSION_ASSET_DOWNLOADS[@]}"; do
    [[ $entry == \#* ]] && continue
    name=${entry%%|*}
    url=${entry#*|}
    [[ -n $name && -n $url && $url != "$entry" ]] || continue
    dest="${ADMINER_INSTALL_DIRECTORY}/${name}"
    http_download_to_file "$dest" "$url"
    chown "${ADMINER_PHP_PROCESS_USER}:${ADMINER_PHP_PROCESS_GROUP}" "$dest"
    chmod "$ADMINER_INSTALLED_FILE_MODE" "$dest"
    log_success "UI asset ${name}"
    count=$((count + 1))
  done
  (( OPTION_INSTALL_UI_EXTENSIONS_ONLY && count == 0 )) \
    && log_fatal "no entries in ADMINER_UI_EXTENSION_ASSET_DOWNLOADS"
}

run_step_verify_http() {
  log_step 5 "Verify HTTP"
  local code
  code=$(curl -fsS -o /dev/null -w '%{http_code}' \
    --connect-timeout "$ADMINER_HTTP_CONNECT_TIMEOUT_HEALTHCHECK_SECONDS" \
    --max-time "$ADMINER_NETWORK_HEALTHCHECK_TIMEOUT_SECONDS" \
    "$ADMINER_HEALTHCHECK_BASE_URL" 2>/dev/null) || code=000
  [[ $code == 200 ]] || log_fatal "HTTP ${code} on ${ADMINER_HEALTHCHECK_BASE_URL}"
  log_success "HTTP 200 at ${ADMINER_PUBLIC_WEB_BASE_URL}"
}

print_final_summary() {
  local from_ver=$1 to_ver=$2 from_build=$3
  local outcome title
  outcome=$(classify_install_outcome "$from_ver" "$to_ver" "$from_build" "$selected_package_build_variant")
  title=$(outcome_title_past "$outcome")

  if (( OPTION_QUIET_OUTPUT )); then
    echo "${title}: Adminer ${from_ver:-none} → ${to_ver} (${selected_package_build_variant}) — ${ADMINER_PUBLIC_WEB_BASE_URL}"
    return
  fi

  cat <<EOF

${COLOR_BOLD}${title}${COLOR_RESET}
      Version   ${from_ver:-none} → ${COLOR_GREEN}${to_ver}${COLOR_RESET}
      Build     ${selected_package_build_variant}
      Latest    ${latest_adminer_version} ${COLOR_DIM}(upstream)${COLOR_RESET}
      Core      ${ADMINER_CORE_FILE_PATH}
      Wrapper   ${ADMINER_WRAPPER_FILE_PATH} ${COLOR_DIM}(unchanged)${COLOR_RESET}
      Browser   ${ADMINER_PUBLIC_WEB_BASE_URL}
      Bookmark  ${ADMINER_DEFAULT_BOOKMARK_URL}
EOF
}

cmd_list_variants() {
  init_terminal_colors
  log_message "${COLOR_BOLD}Package builds${COLOR_RESET}"
  log_detail "full      — all databases (PostgreSQL, MySQL, SQLite, …)  [default, use with pgsql]"
  log_detail "mysql     — MySQL/MariaDB only (smaller)"
  log_detail "en        — English UI only"
  log_detail "mysql-en  — MySQL + English only (smallest)"
}

cmd_list_versions() {
  init_terminal_colors
  local installed=${1:-}
  fetch_github_release_version_list
  resolve_install_target
  log_message "${COLOR_BOLD}Releases${COLOR_RESET} (build: ${selected_package_build_variant})"
  local i ver labels url
  for i in "${!github_release_version_list[@]}"; do
    ver=${github_release_version_list[$i]}
    labels=
    (( i == 0 )) && labels+=" latest"
    [[ $ver == "$installed" ]] && labels+=" installed"
    [[ $ver == "$target_adminer_version" ]] && labels+=" target"
    if (( i == 0 )); then url=$(build_latest_package_url); else url=$(build_github_release_package_url "$ver"); fi
    log_detail "[${i}] ${ver}${labels} — ${url}"
  done
}

cleanup_on_exit() {
  local p
  for p in "${staging_file_paths_to_cleanup[@]}"; do rm -f -- "$p"; done
}

# =============================================================================
# Main
# =============================================================================
main() {
  parse_command_line_options "$@"
  reexec_with_elevation_if_needed
  init_terminal_colors
  trap cleanup_on_exit EXIT

  if (( OPTION_LIST_PACKAGE_BUILDS_ONLY )); then cmd_list_variants; exit 0; fi
  if (( OPTION_INSTALL_UI_EXTENSIONS_ONLY )); then
    log_step 1 "Install UI extensions"
    install_ui_extensions_if_enabled
    exit 0
  fi
  if (( OPTION_LIST_VERSIONS_ONLY )); then
    cmd_list_versions "$(extract_version_from_php_file "$ADMINER_CORE_FILE_PATH")"
    exit 0
  fi

  acquire_single_instance_lock
  (( OPTION_QUIET_OUTPUT )) || log_message "${COLOR_BOLD}${ADMINER_CLI_COMMAND_NAME}${COLOR_RESET}"

  run_step_prepare

  load_installed_build_variant_effective
  local current_outcome
  current_outcome=$(classify_install_outcome "$installed_adminer_version" "$target_adminer_version" \
    "$installed_build_variant_effective" "$selected_package_build_variant")

  if (( OPTION_SUGGESTIONS_ONLY )); then
    log_plan_line "status" "$(outcome_title_present "$current_outcome")"
    log_detail "commands & tips: ${ADMINER_CLI_COMMAND_NAME} --help"
    exit 0
  fi

  if (( OPTION_CHECK_VERSION_ONLY )); then
    log_step 2 "Compare target with installed"
    if [[ $current_outcome == already-installed ]]; then
      log_success "already installed — ${installed_adminer_version} (${selected_package_build_variant})"
      print_already_installed_message
      exit 0
    fi
    print_change_required_message "$current_outcome"
    exit 1
  fi

  if ! run_step_compare; then
    print_already_installed_message
    exit 0
  fi

  [[ -r $ADMINER_PERMANENT_LOGIN_KEY_PATH ]] \
    || log_warning "missing ${ADMINER_PERMANENT_LOGIN_KEY_PATH} — saved login off"

  local staging published_ver prev_ver=$installed_adminer_version prev_build=$installed_build_variant_effective
  staging=$(run_step_download)
  published_ver=$(run_step_validate_and_publish "$staging")
  install_ui_extensions_if_enabled
  run_step_verify_http
  print_final_summary "$prev_ver" "$published_ver" "$prev_build"
}

main "$@"
