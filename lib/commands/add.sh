#!/usr/bin/env bash
# ignite add — add app(s) to a new or existing profile keyword.

cmd_add() {
  ensure_config
  local kw="${1:-}"
  if [ -z "$kw" ] || [[ "$kw" == -* ]]; then
    die "Usage: ignite add <keyword> [app...]"
  fi
  shift
  validate_keyword "$kw" || exit 1

  local current_apps=()
  local line
  if profile_exists "$kw"; then
    while IFS= read -r line; do
      [ -n "$line" ] && current_apps+=("$line")
    done < <(get_profile_apps "$kw")
  fi

  local added_count=0
  local dup existing
  if [ "$#" -gt 0 ]; then
    local non_interactive=1
    [ -t 0 ] && non_interactive=0
    local query_args=("$@")

    if [ "$#" -gt 1 ]; then
      local all_direct=1
      local probe
      for probe in "$@"; do
        if ! resolve_app_path "$probe" >/dev/null 2>&1; then
          all_direct=0
          break
        fi
      done
      if [ "$all_direct" -eq 0 ]; then
        local joined="$*"
        if [ -n "$(match_installed_apps "$joined" | head -n 1)" ]; then
          query_args=("$joined")
        fi
      fi
    fi

    local arg
    for arg in "${query_args[@]}"; do
      if resolve_app_interactive "$arg" "$non_interactive"; then
        dup=0
        for existing in ${current_apps[@]+"${current_apps[@]}"}; do
          if [ "$(to_lower "$existing")" = "$(to_lower "$RESOLVED_APP")" ]; then
            dup=1
            break
          fi
        done
        if [ "$dup" -eq 1 ]; then
          printf "  %s'%s' is already in '%s'.%s\n" "$C_DIM" "$RESOLVED_APP" "$kw" "$C_RESET"
        else
          current_apps+=("$RESOLVED_APP")
          printf "  %s+%s %s\n" "$C_GREEN" "$C_RESET" "$RESOLVED_APP"
          added_count=$((added_count + 1))
        fi
      else
        exit 1
      fi
    done
  else
    local raw_app=""
    while true; do
      printf "App to add to '%s' (leave empty to save): " "$kw"
      IFS= read -r raw_app || break
      raw_app="$(trim "$raw_app")"
      [ -z "$raw_app" ] && break
      if resolve_app_interactive "$raw_app" 0; then
        dup=0
        for existing in ${current_apps[@]+"${current_apps[@]}"}; do
          if [ "$(to_lower "$existing")" = "$(to_lower "$RESOLVED_APP")" ]; then
            dup=1
            break
          fi
        done
        if [ "$dup" -eq 1 ]; then
          printf "  %s'%s' is already in '%s'.%s\n" "$C_DIM" "$RESOLVED_APP" "$kw" "$C_RESET"
        else
          current_apps+=("$RESOLVED_APP")
          printf "  %s+%s %s\n" "$C_GREEN" "$C_RESET" "$RESOLVED_APP"
          added_count=$((added_count + 1))
        fi
      fi
    done
  fi

  if [ "$added_count" -eq 0 ]; then
    printf "No changes made to '%s'.\n" "$kw"
    return 0
  fi

  save_profile_apps "$kw" "${current_apps[@]}"
  printf "Updated profile '%s'.\n" "$kw"
}
