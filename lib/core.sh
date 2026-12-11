#!/usr/bin/env bash
# Shared constants, formatting, validation, and JSON config helpers.
# shellcheck disable=SC2034

IGNITION_VERSION="0.1.1"
CONFIG_FILE="${IGNITION_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/ignition/config.json}"
RESERVED_KEYWORDS="init list ls add remove rm status quit stop doctor help version run"

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_GREEN=$'\033[32m'
  C_YELLOW=$'\033[33m'
  C_RED=$'\033[31m'
  C_DIM=$'\033[2m'
  C_BOLD=$'\033[1m'
  C_RESET=$'\033[0m'
else
  C_GREEN=""
  C_YELLOW=""
  C_RED=""
  C_DIM=""
  C_BOLD=""
  C_RESET=""
fi

die() {
  printf "%serror:%s %s\n" "$C_RED" "$C_RESET" "$*" >&2
  exit 1
}

require_macos_deps() {
  command -v jq >/dev/null 2>&1 || die "'jq' is required (built into macOS 15+, or install via 'brew install jq')."
  command -v open >/dev/null 2>&1 || die "'open' command not found (macOS required)."
}

to_lower() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

trim() {
  printf '%s' "$1" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
}

is_reserved_keyword() {
  local kw="$1"
  local w
  for w in $RESERVED_KEYWORDS; do
    if [ "$kw" = "$w" ]; then
      return 0
    fi
  done
  return 1
}

validate_keyword() {
  local kw="$1"
  if [ -z "$kw" ]; then
    printf "Keyword cannot be empty.\n" >&2
    return 1
  fi
  if ! printf '%s' "$kw" | grep -Eq '^[A-Za-z0-9_-]+$'; then
    printf "Keyword '%s' may only contain letters, numbers, '-' and '_'.\n" "$kw" >&2
    return 1
  fi
  if is_reserved_keyword "$kw"; then
    printf "'%s' is a reserved command name. Choose a different keyword.\n" "$kw" >&2
    return 1
  fi
  return 0
}

validate_config_schema() {
  jq -e '
    (.profiles | type == "object") and
    ([.profiles[] | (type == "array" and all(.[]; type == "string" and length > 0))] | all)
  ' "$CONFIG_FILE" >/dev/null 2>&1
}

resolve_file_path() {
  local target="$1"
  local dir
  while [ -L "$target" ]; do
    dir="$(cd -P "$(dirname "$target")" && pwd)"
    target="$(readlink "$target")"
    [[ "$target" != /* ]] && target="$dir/$target"
  done
  printf '%s\n' "$target"
}

ensure_config() {
  local real_cfg
  real_cfg="$(resolve_file_path "$CONFIG_FILE")"
  local dir
  dir="$(dirname "$real_cfg")"
  if [ ! -d "$dir" ]; then
    mkdir -p "$dir"
  fi
  if [ ! -f "$real_cfg" ]; then
    printf '{\n  "version": 1,\n  "profiles": {}\n}\n' >"$real_cfg"
  fi
  if ! validate_config_schema; then
    die "Invalid config JSON at $CONFIG_FILE (run 'ignite doctor' for details)."
  fi
}

write_config() {
  local content="$1"
  local real_cfg
  real_cfg="$(resolve_file_path "$CONFIG_FILE")"
  local tmp="${real_cfg}.tmp.$$"
  printf '%s\n' "$content" >"$tmp"
  mv "$tmp" "$real_cfg"
}

profile_exists() {
  local kw="$1"
  jq -e --arg kw "$kw" '.profiles | has($kw)' "$CONFIG_FILE" >/dev/null 2>&1
}

get_profile_apps() {
  local kw="$1"
  jq -r --arg kw "$kw" '.profiles[$kw][]? // empty' "$CONFIG_FILE"
}

save_profile_apps() {
  local kw="$1"
  shift
  local apps_json="[]"
  if [ "$#" -gt 0 ]; then
    apps_json="$(printf '%s\n' "$@" | jq -R . | jq -s '
      reduce .[] as $item (
        [];
        if any(.[]; ascii_downcase == ($item | ascii_downcase)) then . else . + [$item] end
      )
    ')"
  fi
  local updated
  updated="$(jq --arg kw "$kw" --argjson apps "$apps_json" '.profiles[$kw] = $apps' "$CONFIG_FILE")"
  write_config "$updated"
}

usage() {
  cat <<EOF
${C_BOLD}ignition${C_RESET} (ignite v${IGNITION_VERSION}) — macOS application launcher

${C_BOLD}USAGE${C_RESET}
  ignite <keyword> [options]        Launch all apps in a profile keyword
  ignite init                       Interactive setup for a profile keyword
  ignite list [keyword]             List saved profiles and their apps
  ignite add <keyword> [app...]     Add app(s) to a new or existing profile
  ignite remove <keyword> [app...]  Remove app(s) from a profile, or delete profile
  ignite status [keyword]           Check running/stopped status of configured apps
  ignite quit <keyword> [-y] [-f]   Quit running apps in a profile (-f to force)
  ignite doctor                     Validate dependencies, config, and app paths

${C_BOLD}LAUNCH OPTIONS${C_RESET}
  -b, --background                  Launch apps in background without stealing focus (open -g)
  -f, --force                       Open/focus apps even if already running
  -n, --dry-run                     Preview 'open' commands without launching apps

${C_BOLD}QUIT OPTIONS${C_RESET}
  -y, --yes                         Skip confirmation prompt
  -f, --force                       Force terminate apps that stay open after graceful quit
  -n, --dry-run                     Preview which running apps would be quit

${C_BOLD}CONFIG${C_RESET}
  ${CONFIG_FILE}
EOF
}
