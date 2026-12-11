#!/usr/bin/env bash
# ignite <keyword> — launch applications in one or more profile keywords.

cmd_launch() {
  ensure_config
  local background=0
  local force=0
  local dry_run=0
  local keywords=()

  while [ "$#" -gt 0 ]; do
    case "$1" in
      -b | --background) background=1 ;;
      -f | --force) force=1 ;;
      -n | --dry-run) dry_run=1 ;;
      -*)
        die "Unknown option '$1'. Run 'ignite help' for usage."
        ;;
      *)
        keywords+=("$1")
        ;;
    esac
    shift
  done

  if [ "${#keywords[@]}" -eq 0 ]; then
    usage
    exit 1
  fi

  local kw
  for kw in "${keywords[@]}"; do
    profile_exists "$kw" || die "Profile '$kw' not found. Run 'ignite list' to see saved profiles or 'ignite init' to create one."
  done

  local exit_code=0
  local app app_path open_args
  for kw in "${keywords[@]}"; do
    printf "%sIgniting '%s'...%s\n" "$C_BOLD" "$kw" "$C_RESET"
    while IFS= read -r app; do
      [ -z "$app" ] && continue
      if ! app_path="$(resolve_app_path "$app")"; then
        printf "  %s[missing]%s %s (not found in Applications)\n" "$C_RED" "$C_RESET" "$app" >&2
        exit_code=1
        continue
      fi

      if [ "$force" -eq 0 ] && is_app_running "$app" "$app_path"; then
        printf "  %s[skip]%s    %s (already running)\n" "$C_DIM" "$C_RESET" "$app"
        continue
      fi

      open_args=("-a" "$app_path")
      if [ "$background" -eq 1 ]; then
        open_args=("-g" "-a" "$app_path")
      fi

      if [ "$dry_run" -eq 1 ]; then
        printf "  %s[dry-run]%s open %s\n" "$C_YELLOW" "$C_RESET" "${open_args[*]}"
      else
        if open "${open_args[@]}" </dev/null; then
          printf "  %s[opened]%s  %s\n" "$C_GREEN" "$C_RESET" "$app"
        else
          printf "  %s[failed]%s  %s\n" "$C_RED" "$C_RESET" "$app" >&2
          exit_code=1
        fi
      fi
    done < <(get_profile_apps "$kw")
  done

  return "$exit_code"
}
