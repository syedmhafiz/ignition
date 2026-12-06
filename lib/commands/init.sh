#!/usr/bin/env bash
# ignite init — interactive setup wizard for a profile keyword.

cmd_init() {
  ensure_config
  local kw=""

  while true; do
    printf "Profile keyword: "
    IFS= read -r kw || exit 1
    kw="$(trim "$kw")"
    if validate_keyword "$kw"; then
      break
    fi
  done

  if profile_exists "$kw"; then
    local overwrite=""
    printf "Profile '%s' already exists. Overwrite? [y/N]: " "$kw"
    IFS= read -r overwrite || overwrite="n"
    case "$overwrite" in
      [Yy] | [Yy][Ee][Ss]) ;;
      *)
        printf "Aborted.\n"
        return 0
        ;;
    esac
  fi

  local apps=()
  local count=1
  local raw_app=""

  while true; do
    printf "App %d (leave empty to save): " "$count"
    IFS= read -r raw_app || break
    raw_app="$(trim "$raw_app")"
    if [ -z "$raw_app" ]; then
      break
    fi
    if resolve_app_interactive "$raw_app" 0; then
      local dup=0
      local existing
      for existing in ${apps[@]+"${apps[@]}"}; do
        if [ "$(to_lower "$existing")" = "$(to_lower "$RESOLVED_APP")" ]; then
          dup=1
          break
        fi
      done
      if [ "$dup" -eq 1 ]; then
        printf "  %s'%s' is already in '%s'.%s\n" "$C_DIM" "$RESOLVED_APP" "$kw" "$C_RESET"
      else
        apps+=("$RESOLVED_APP")
        printf "  %s+%s %s\n" "$C_GREEN" "$C_RESET" "$RESOLVED_APP"
        count=$((count + 1))
      fi
    fi
  done

  if [ "${#apps[@]}" -eq 0 ]; then
    printf "No applications selected. Profile '%s' was not saved.\n" "$kw"
    return 0
  fi

  save_profile_apps "$kw" "${apps[@]}"
  printf "Saved profile '%s' (%d app%s). Run: ignite %s\n" \
    "$kw" "${#apps[@]}" "$([ "${#apps[@]}" -eq 1 ] && printf '' || printf 's')" "$kw"
}
