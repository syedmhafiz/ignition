#!/usr/bin/env bash
# ignite list — list configured profile keywords and their apps.

cmd_list() {
  if [ "$#" -gt 1 ] || [[ "${1:-}" == -* ]]; then
    die "Usage: ignite list [keyword]"
  fi
  ensure_config
  local filter_kw="${1:-}"

  if [ -n "$filter_kw" ]; then
    profile_exists "$filter_kw" || die "Profile '$filter_kw' not found."
    printf "%s%s%s\n" "$C_BOLD" "$filter_kw" "$C_RESET"
    local app
    while IFS= read -r app; do
      [ -n "$app" ] && printf "  - %s\n" "$app"
    done < <(get_profile_apps "$filter_kw")
    return 0
  fi

  local keys=()
  local k
  while IFS= read -r k; do
    [ -n "$k" ] && keys+=("$k")
  done < <(jq -r '.profiles | keys[]' "$CONFIG_FILE")

  if [ "${#keys[@]}" -eq 0 ]; then
    printf "No profiles configured yet. Run 'ignite init' to create one.\n"
    return 0
  fi

  for k in "${keys[@]}"; do
    printf "%s%s%s\n" "$C_BOLD" "$k" "$C_RESET"
    local app
    while IFS= read -r app; do
      [ -n "$app" ] && printf "  - %s\n" "$app"
    done < <(get_profile_apps "$k")
  done
}
