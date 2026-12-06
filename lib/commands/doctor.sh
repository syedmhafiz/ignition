#!/usr/bin/env bash
# ignite doctor — check macOS tools, config JSON, and configured app bundles.

cmd_doctor() {
  local issues=0
  printf "%sChecking environment...%s\n" "$C_BOLD" "$C_RESET"

  local tool
  for tool in open jq plutil osascript lsappinfo; do
    if command -v "$tool" >/dev/null 2>&1; then
      printf "  %s[ok]%s      %s (%s)\n" "$C_GREEN" "$C_RESET" "$tool" "$(command -v "$tool")"
    else
      printf "  %s[missing]%s %s\n" "$C_RED" "$C_RESET" "$tool"
      issues=$((issues + 1))
    fi
  done

  printf "\n%sChecking config (%s)...%s\n" "$C_BOLD" "$CONFIG_FILE" "$C_RESET"
  if [ ! -f "$CONFIG_FILE" ]; then
    if [ "$issues" -gt 0 ]; then
      printf "\nDoctor found %d issue(s).\n" "$issues"
      return 1
    fi
    printf "  %s[info]%s    Config file not created yet (run 'ignite init').\n" "$C_DIM" "$C_RESET"
    return 0
  fi

  if ! command -v jq >/dev/null 2>&1; then
    printf "  %s[skip]%s    Cannot validate config JSON until 'jq' is installed.\n" "$C_YELLOW" "$C_RESET"
    return 1
  fi

  if ! validate_config_schema; then
    printf "  %s[error]%s   Malformed JSON or invalid 'profiles' schema (expected object of string arrays).\n" "$C_RED" "$C_RESET"
    return 1
  fi
  printf "  %s[ok]%s      Valid JSON schema\n" "$C_GREEN" "$C_RESET"

  local keys=()
  local k
  while IFS= read -r k; do
    [ -n "$k" ] && keys+=("$k")
  done < <(jq -r '.profiles | keys[]' "$CONFIG_FILE")

  local app app_path
  for k in ${keys[@]+"${keys[@]}"}; do
    while IFS= read -r app; do
      [ -z "$app" ] && continue
      if app_path="$(resolve_app_path "$app")"; then
        printf "  %s[ok]%s      %s -> %s (%s)\n" "$C_GREEN" "$C_RESET" "$k" "$app" "$app_path"
      else
        printf "  %s[missing]%s %s -> '%s' not found in Applications\n" "$C_RED" "$C_RESET" "$k" "$app"
        issues=$((issues + 1))
      fi
    done < <(get_profile_apps "$k")
  done

  if [ "$issues" -gt 0 ]; then
    printf "\nDoctor found %d issue(s).\n" "$issues"
    return 1
  fi
  printf "\nAll checks passed.\n"
}
