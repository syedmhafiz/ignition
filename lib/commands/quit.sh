#!/usr/bin/env bash
# ignite quit — gracefully quit running apps in a profile keyword.

cmd_quit() {
  ensure_config
  local yes_flag=0
  local dry_run=0
  local kw=""

  while [ "$#" -gt 0 ]; do
    case "$1" in
      -y | --yes) yes_flag=1 ;;
      -n | --dry-run) dry_run=1 ;;
      -*) die "Unknown flag '$1' for quit." ;;
      *)
        if [ -z "$kw" ]; then
          kw="$1"
        else
          die "Usage: ignite quit <keyword> [-y] [-n]"
        fi
        ;;
    esac
    shift
  done

  [ -n "$kw" ] || die "Usage: ignite quit <keyword> [-y] [-n]"
  profile_exists "$kw" || die "Profile '$kw' not found."

  if [ "$yes_flag" -eq 0 ] && [ "$dry_run" -eq 0 ]; then
    local ans=""
    printf "Gracefully quit running apps in '%s'? [y/N]: " "$kw"
    IFS= read -r ans || ans="n"
    case "$ans" in
      [Yy] | [Yy][Ee][Ss]) ;;
      *)
        printf "Aborted.\n"
        return 0
        ;;
    esac
  fi

  local exit_code=0
  local app app_path bundle_id
  while IFS= read -r app; do
    [ -z "$app" ] && continue
    app_path="$(resolve_app_path "$app" || true)"
    if ! is_app_running "$app" "$app_path"; then
      printf "  %s[skip]%s    %s (not running)\n" "$C_DIM" "$C_RESET" "$app"
      continue
    fi
    if [ "$dry_run" -eq 1 ]; then
      printf "  %s[dry-run]%s quit %s\n" "$C_YELLOW" "$C_RESET" "$app"
      continue
    fi
    bundle_id=""
    if [ -n "$app_path" ]; then
      bundle_id="$(get_bundle_id "$app_path" || true)"
    fi
    if quit_app_macos "$app" "$bundle_id"; then
      printf "  %s[quit]%s    %s\n" "$C_YELLOW" "$C_RESET" "$app"
    else
      printf "  %s[failed]%s  %s\n" "$C_RED" "$C_RESET" "$app" >&2
      exit_code=1
    fi
  done < <(get_profile_apps "$kw")

  return "$exit_code"
}
