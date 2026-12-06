#!/usr/bin/env bash
# ignite status — check running vs stopped state of configured apps.

cmd_status() {
  if [ "$#" -gt 1 ] || [[ "${1:-}" == -* ]]; then
    die "Usage: ignite status [keyword]"
  fi
  ensure_config
  local filter_kw="${1:-}"
  local keys=()

  if [ -n "$filter_kw" ]; then
    profile_exists "$filter_kw" || die "Profile '$filter_kw' not found."
    keys+=("$filter_kw")
  else
    local k
    while IFS= read -r k; do
      [ -n "$k" ] && keys+=("$k")
    done < <(jq -r '.profiles | keys[]' "$CONFIG_FILE")
  fi

  if [ "${#keys[@]}" -eq 0 ]; then
    printf "No profiles configured. Run 'ignite init' first.\n"
    return 0
  fi

  local kw app app_path
  for kw in "${keys[@]}"; do
    printf "%s%s%s\n" "$C_BOLD" "$kw" "$C_RESET"
    while IFS= read -r app; do
      [ -z "$app" ] && continue
      if ! app_path="$(resolve_app_path "$app")"; then
        printf "  %s[missing]%s %s\n" "$C_RED" "$C_RESET" "$app"
      elif is_app_running "$app" "$app_path"; then
        printf "  %s[running]%s %s\n" "$C_GREEN" "$C_RESET" "$app"
      else
        printf "  %s[stopped]%s %s\n" "$C_DIM" "$C_RESET" "$app"
      fi
    done < <(get_profile_apps "$kw")
  done
}
