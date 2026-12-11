#!/usr/bin/env bash
# ignite remove — remove specific app(s) from a profile or delete the profile.

cmd_remove() {
  ensure_config
  local yes_flag=0
  local args=()
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -y | --yes) yes_flag=1 ;;
      *) args+=("$1") ;;
    esac
    shift
  done

  if [ "${#args[@]}" -eq 0 ]; then
    die "Usage: ignite remove <keyword> [app...] [-y]"
  fi

  local kw="${args[0]}"
  profile_exists "$kw" || die "Profile '$kw' not found."

  if [ "${#args[@]}" -eq 1 ]; then
    if [ "$yes_flag" -eq 0 ]; then
      local ans=""
      printf "Remove profile '%s'? [y/N]: " "$kw"
      IFS= read -r ans || ans="n"
      case "$ans" in
        [Yy] | [Yy][Ee][Ss]) ;;
        *)
          printf "Aborted.\n"
          return 0
          ;;
      esac
    fi
    local updated
    updated="$(jq --arg kw "$kw" 'del(.profiles[$kw])' "$CONFIG_FILE")"
    write_config "$updated"
    printf "Removed profile '%s'.\n" "$kw"
    return 0
  fi

  local current_apps=()
  local app
  while IFS= read -r app; do
    [ -n "$app" ] && current_apps+=("$app")
  done < <(get_profile_apps "$kw")

  local targets=()
  local idx=1
  while [ "$idx" -lt "${#args[@]}" ]; do
    targets+=("${args[$idx]}")
    idx=$((idx + 1))
  done

  if [ "${#targets[@]}" -gt 1 ]; then
    local joined_target="${targets[*]}"
    local app_check found_joined=0
    for app_check in ${current_apps[@]+"${current_apps[@]}"}; do
      if [ "$(to_lower "$app_check")" = "$(to_lower "${joined_target%.app}")" ]; then
        found_joined=1
        break
      fi
    done
    if [ "$found_joined" -eq 0 ]; then
      local resolved_joined
      resolved_joined="$(resolve_app_path "$joined_target" || true)"
      if [ -n "$resolved_joined" ]; then
        joined_target="$(basename "$resolved_joined" .app)"
        found_joined=1
      fi
    fi
    if [ "$found_joined" -eq 1 ]; then
      targets=("$joined_target")
    fi
  fi

  local normalized_targets=()
  local raw_target resolved_target stripped_target
  for raw_target in "${targets[@]}"; do
    raw_target="$(trim "${raw_target%.app}")"
    resolved_target="$(resolve_app_path "$raw_target" || true)"
    if [ -n "$resolved_target" ]; then
      normalized_targets+=("$(basename "$resolved_target" .app)")
    else
      stripped_target="$(to_lower "$raw_target")"
      case "$stripped_target" in
        *" desktop") stripped_target="$(trim "${stripped_target% desktop}")" ;;
        *" app") stripped_target="$(trim "${stripped_target% app}")" ;;
      esac
      normalized_targets+=("$stripped_target")
    fi
  done

  local remaining=()
  local removed_any=0
  local target matched
  for app in ${current_apps[@]+"${current_apps[@]}"}; do
    matched=0
    for target in "${normalized_targets[@]}"; do
      if [ "$(to_lower "$app")" = "$(to_lower "$target")" ]; then
        matched=1
        removed_any=1
        printf "  %s-%s %s\n" "$C_RED" "$C_RESET" "$app"
        break
      fi
    done
    [ "$matched" -eq 0 ] && remaining+=("$app")
  done

  if [ "$removed_any" -eq 0 ]; then
    die "None of the specified apps were found in profile '$kw'."
  fi

  if [ "${#remaining[@]}" -eq 0 ]; then
    local updated
    updated="$(jq --arg kw "$kw" 'del(.profiles[$kw])' "$CONFIG_FILE")"
    write_config "$updated"
    printf "Profile '%s' is now empty and was removed.\n" "$kw"
  else
    save_profile_apps "$kw" "${remaining[@]}"
    printf "Updated profile '%s'.\n" "$kw"
  fi
}
