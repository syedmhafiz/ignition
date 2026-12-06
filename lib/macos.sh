#!/usr/bin/env bash
# macOS application discovery, fuzzy matching, bundle metadata, and running state.

list_installed_apps() {
  local search_dirs=()
  local d
  if [ -n "${IGNITION_APP_DIRS:-}" ]; then
    local IFS=":"
    for d in $IGNITION_APP_DIRS; do
      [ -d "$d" ] && search_dirs+=("$d")
    done
  else
    for d in \
      "/Applications" \
      "/Applications/Utilities" \
      "$HOME/Applications" \
      "/System/Applications" \
      "/System/Applications/Utilities"; do
      [ -d "$d" ] && search_dirs+=("$d")
    done
  fi

  if [ "${#search_dirs[@]}" -eq 0 ]; then
    return 0
  fi

  find -L "${search_dirs[@]}" -maxdepth 2 -name "*.app" -type d -prune 2>/dev/null | sort -u
}

resolve_app_path() {
  local app="$1"
  if [ -d "$app" ] && [[ "$app" == *.app ]]; then
    printf '%s\n' "$app"
    return 0
  fi

  local name="${app%.app}"
  local candidate d

  if [ -n "${IGNITION_APP_DIRS:-}" ]; then
    local IFS=":"
    for d in $IGNITION_APP_DIRS; do
      candidate="$d/$name.app"
      if [ -d "$candidate" ]; then
        printf '%s\n' "$candidate"
        return 0
      fi
    done
  else
    for d in \
      "/Applications" \
      "$HOME/Applications" \
      "/System/Applications" \
      "/Applications/Utilities" \
      "/System/Applications/Utilities"; do
      candidate="$d/$name.app"
      if [ -d "$candidate" ]; then
        printf '%s\n' "$candidate"
        return 0
      fi
    done
  fi

  local lower_target
  lower_target="$(to_lower "$name")"
  local path base
  while IFS= read -r path; do
    [ -z "$path" ] && continue
    base="$(basename "$path" .app)"
    if [ "$(to_lower "$base")" = "$lower_target" ]; then
      printf '%s\n' "$path"
      return 0
    fi
  done < <(list_installed_apps)

  return 1
}

get_bundle_id() {
  local app_path="$1"
  local plist="$app_path/Contents/Info.plist"
  if [ ! -f "$plist" ]; then
    return 1
  fi
  if command -v plutil >/dev/null 2>&1; then
    plutil -extract CFBundleIdentifier raw -o - "$plist" 2>/dev/null && return 0
  fi
  defaults read "$app_path/Contents/Info" CFBundleIdentifier 2>/dev/null || return 1
}

is_app_running() {
  local app_name="$1"
  local app_path="${2:-}"
  local bundle_id=""

  if [ -z "$app_path" ]; then
    app_path="$(resolve_app_path "$app_name" || true)"
  fi
  if [ -n "$app_path" ]; then
    bundle_id="$(get_bundle_id "$app_path" || true)"
  fi

  if [ -n "$bundle_id" ] && command -v lsappinfo >/dev/null 2>&1; then
    local found
    found="$(lsappinfo find "bundleID=$bundle_id" 2>/dev/null || true)"
    if [ -n "$found" ]; then
      return 0
    fi
    return 1
  fi

  local exec_name="$app_name"
  if [ -n "$app_path" ] && [ -f "$app_path/Contents/Info.plist" ] && command -v plutil >/dev/null 2>&1; then
    exec_name="$(plutil -extract CFBundleExecutable raw -o - "$app_path/Contents/Info.plist" 2>/dev/null || printf '%s' "$app_name")"
  fi
  pgrep -x "$exec_name" >/dev/null 2>&1
}

quit_app_macos() {
  local app_name="$1"
  local bundle_id="${2:-}"
  if [ -n "$bundle_id" ]; then
    osascript - "$bundle_id" >/dev/null 2>&1 <<'APPLESCRIPT'
on run argv
  tell application id (item 1 of argv) to quit
end run
APPLESCRIPT
  else
    osascript - "$app_name" >/dev/null 2>&1 <<'APPLESCRIPT'
on run argv
  tell application (item 1 of argv) to quit
end run
APPLESCRIPT
  fi
}

match_installed_apps() {
  local query
  query="$(trim "${1%.app}")"
  local q_lower
  q_lower="$(to_lower "$query")"
  if [ -z "$q_lower" ]; then
    return 0
  fi
  local q_compact
  q_compact="$(printf '%s' "$q_lower" | tr -d ' _-')"

  local exact_matches=()
  local substring_matches=()
  local fuzzy_matches=()

  local path name lower compact initials word last_word initials_plus_last
  local words=()
  while IFS= read -r path; do
    [ -z "$path" ] && continue
    name="$(basename "$path" .app)"
    lower="$(to_lower "$name")"
    compact="$(printf '%s' "$lower" | tr -d ' _-')"

    if [ "$lower" = "$q_lower" ]; then
      exact_matches+=("$name")
      continue
    fi

    if [[ "$lower" == *"$q_lower"* ]] || { [ -n "$q_compact" ] && [[ "$compact" == *"$q_compact"* ]]; }; then
      substring_matches+=("$name")
      continue
    fi

    if [ -z "$q_compact" ]; then
      continue
    fi

    initials=""
    last_word=""
    IFS=' ' read -r -a words <<<"$lower"
    for word in ${words[@]+"${words[@]}"}; do
      [ -z "$word" ] && continue
      initials="${initials}${word:0:1}"
      last_word="$word"
    done
    initials_plus_last=""
    if [ "${#initials}" -gt 1 ]; then
      initials_plus_last="${initials:0:${#initials}-1}${last_word}"
    fi

    if [ "$q_compact" = "$initials" ] || { [ -n "$initials_plus_last" ] && [[ "$initials_plus_last" == "$q_compact"* ]]; }; then
      fuzzy_matches+=("$name")
    fi
  done < <(list_installed_apps)

  if [ "${#exact_matches[@]}" -gt 0 ]; then
    printf '%s\n' "${exact_matches[@]}" | awk '!seen[$0]++'
    return 0
  fi

  {
    [ "${#substring_matches[@]}" -gt 0 ] && printf '%s\n' "${substring_matches[@]}"
    [ "${#fuzzy_matches[@]}" -gt 0 ] && printf '%s\n' "${fuzzy_matches[@]}"
  } | awk '!seen[$0]++'
}

export RESOLVED_APP=""
resolve_app_interactive() {
  local input="$1"
  local non_interactive="${2:-0}"
  RESOLVED_APP=""

  local matches=()
  local line
  while IFS= read -r line; do
    [ -n "$line" ] && matches+=("$line")
  done < <(match_installed_apps "$input")

  if [ "${#matches[@]}" -eq 0 ]; then
    printf "  %sNo installed application matching '%s'.%s\n" "$C_YELLOW" "$input" "$C_RESET" >&2
    return 1
  fi

  if [ "${#matches[@]}" -eq 1 ]; then
    local candidate="${matches[0]}"
    if [ "$(to_lower "$candidate")" = "$(to_lower "${input%.app}")" ] || [ "$non_interactive" = "1" ]; then
      RESOLVED_APP="$candidate"
      return 0
    fi
    local confirm=""
    printf "  Use '%s'? [Y/n]: " "$candidate"
    IFS= read -r confirm || confirm="y"
    case "$confirm" in
      "" | [Yy] | [Yy][Ee][Ss])
        RESOLVED_APP="$candidate"
        return 0
        ;;
      *)
        return 1
        ;;
    esac
  fi

  if [ "$non_interactive" = "1" ]; then
    printf "  %sAmbiguous app '%s' (matches: %s). Specify a fuller name.%s\n" \
      "$C_YELLOW" "$input" "$(IFS=', '; printf '%s' "${matches[*]}")" "$C_RESET" >&2
    return 1
  fi

  local idx=1
  local m
  for m in "${matches[@]}"; do
    printf "  %d) %s\n" "$idx" "$m"
    idx=$((idx + 1))
  done

  local choice=""
  printf "  Select [1-%d, or Enter to skip]: " "${#matches[@]}"
  IFS= read -r choice || choice=""
  if [ -z "$choice" ]; then
    return 1
  fi
  if printf '%s' "$choice" | grep -Eq '^[0-9]+$' && [ "$choice" -ge 1 ] && [ "$choice" -le "${#matches[@]}" ]; then
    RESOLVED_APP="${matches[$((choice - 1))]}"
    return 0
  fi

  printf "  %sSkipped.%s\n" "$C_DIM" "$C_RESET"
  return 1
}
