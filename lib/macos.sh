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
  local path base nested nested_base
  local nested_match=""
  while IFS= read -r path; do
    [ -z "$path" ] && continue
    base="$(basename "$path" .app)"
    if [ "$(to_lower "$base")" = "$lower_target" ]; then
      printf '%s\n' "$path"
      return 0
    fi
    if [ -z "$nested_match" ] && [ -d "$path/Contents/MacOS" ]; then
      for nested in "$path/Contents/MacOS/"*.app; do
        [ -d "$nested" ] || continue
        nested_base="$(basename "$nested" .app)"
        if [ "$(to_lower "$nested_base")" = "$lower_target" ]; then
          nested_match="$path"
          break
        fi
      done
    fi
  done < <(list_installed_apps)

  if [ -n "$nested_match" ]; then
    printf '%s\n' "$nested_match"
    return 0
  fi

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

get_app_bundle_ids() {
  local app_path="$1"
  [ -n "$app_path" ] || return 0
  local real_app
  real_app="$(resolve_file_path "$app_path")"

  local ids=()
  local bid nested
  bid="$(get_bundle_id "$real_app" || true)"
  [ -n "$bid" ] && ids+=("$bid")

  if [ -d "$real_app/Contents/MacOS" ]; then
    for nested in "$real_app/Contents/MacOS/"*.app; do
      [ -d "$nested" ] || continue
      bid="$(get_bundle_id "$nested" || true)"
      [ -n "$bid" ] && ids+=("$bid")
    done
  fi

  if [ "${#ids[@]}" -gt 0 ]; then
    printf '%s\n' "${ids[@]}" | awk '!seen[$0]++'
  fi
}

is_bundle_id_running() {
  local bid="$1"
  [ -n "$bid" ] || return 1
  command -v lsappinfo >/dev/null 2>&1 || return 1
  local found
  found="$(lsappinfo find "bundleID=$bid" 2>/dev/null || true)"
  [ -n "$found" ]
}

has_any_bundle_id_running() {
  local app_path="$1"
  [ -n "$app_path" ] || return 1
  local bid
  while IFS= read -r bid; do
    [ -z "$bid" ] && continue
    if is_bundle_id_running "$bid"; then
      return 0
    fi
  done < <(get_app_bundle_ids "$app_path")
  return 1
}

has_foreground_bundle_id() {
  local app_path="$1"
  [ -n "$app_path" ] || return 1
  command -v lsappinfo >/dev/null 2>&1 || return 1

  local bid found asn info
  while IFS= read -r bid; do
    [ -z "$bid" ] && continue
    found="$(lsappinfo find "bundleID=$bid" 2>/dev/null || true)"
    [ -z "$found" ] && continue
    while IFS= read -r asn; do
      [ -z "$asn" ] && continue
      info="$(lsappinfo info -only applicationtype "${asn}:" 2>/dev/null || true)"
      if [[ "$info" == *'type="Foreground"'* ]]; then
        return 0
      fi
    done < <(printf '%s\n' "$found" | grep -Eo 'ASN:0x[0-9a-fA-F]+-0x[0-9a-fA-F]+' || true)
  done < <(get_app_bundle_ids "$app_path")

  return 1
}

list_app_pids() {
  local app_path="$1"
  local subpath="${2:-Contents/MacOS}"
  [ -n "$app_path" ] || return 0

  local logical_dir="${app_path%/}/${subpath%/}"
  local real_app
  real_app="$(resolve_file_path "$app_path")"
  local dir_target="${real_app%/}/${subpath%/}"
  [ -d "$dir_target" ] || return 0

  local phys_dir
  phys_dir="$(cd -P "$dir_target" 2>/dev/null && pwd || printf '%s' "$dir_target")"

  local p1="${logical_dir}/"
  local p2="${dir_target}/"
  local p3="${phys_dir}/"

  ps -U "$(id -u)" -o pid=,command= 2>/dev/null | awk -v p1="$p1" -v p2="$p2" -v p3="$p3" -v self="$$" -v parent="${PPID:-0}" '
    function matches(s) {
      return (index(s, p1) == 1 || index(s, p2) == 1 || index(s, p3) == 1)
    }
    {
      pid = $1
      if (pid == "" || pid == self || pid == parent) next
      sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "")
      if (matches($0)) {
        print pid
        next
      }
      sub(/^\/(usr\/)?bin\/(ba|z)?sh([[:space:]]+-[a-zA-Z]+)*[[:space:]]+/, "")
      if (matches($0)) {
        print pid
      }
    }
  '
}

terminate_app_pids() {
  local sig="$1"
  shift
  local pid
  for pid in "$@"; do
    [ -n "$pid" ] || continue
    kill "-$sig" "$pid" >/dev/null 2>&1 || true
  done
}

is_app_running() {
  local app_name="$1"
  local app_path="${2:-}"

  if [ -z "$app_path" ]; then
    app_path="$(resolve_app_path "$app_name" || true)"
  fi

  local has_bundle_ids=0
  if [ -n "$app_path" ]; then
    local bid
    while IFS= read -r bid; do
      [ -z "$bid" ] && continue
      has_bundle_ids=1
      if is_bundle_id_running "$bid"; then
        return 0
      fi
    done < <(get_app_bundle_ids "$app_path")

    local macos_pid
    macos_pid="$(list_app_pids "$app_path" "Contents/MacOS" | head -n 1)"
    if [ -n "$macos_pid" ]; then
      return 0
    fi

    if [ "$has_bundle_ids" -eq 1 ] && command -v lsappinfo >/dev/null 2>&1; then
      return 1
    fi
  fi

  local exec_name="$app_name"
  if [ -n "$app_path" ] && [ -f "$app_path/Contents/Info.plist" ] && command -v plutil >/dev/null 2>&1; then
    exec_name="$(plutil -extract CFBundleExecutable raw -o - "$app_path/Contents/Info.plist" 2>/dev/null || printf '%s' "$app_name")"
  fi
  pgrep -x "$exec_name" >/dev/null 2>&1
}

# Returns:
#   0 -> application is completely stopped
#   2 -> foreground GUI application remained open after graceful quit (without --force)
#   1 -> failed to stop application
quit_app_macos() {
  local app_name="$1"
  local app_path="${2:-}"
  local force="${3:-0}"

  if [ -z "$app_path" ]; then
    app_path="$(resolve_app_path "$app_name" || true)"
  fi

  local bundle_ids=()
  local bid
  if [ -n "$app_path" ]; then
    while IFS= read -r bid; do
      [ -n "$bid" ] && bundle_ids+=("$bid")
    done < <(get_app_bundle_ids "$app_path")
  fi

  local primary_bid="${bundle_ids[0]:-}"
  if [ "$primary_bid" = "com.docker.docker" ] && command -v docker >/dev/null 2>&1; then
    if [ "$force" -eq 1 ]; then
      docker desktop stop --force --timeout 8 </dev/null >/dev/null 2>&1 || true
    else
      docker desktop stop --timeout 8 </dev/null >/dev/null 2>&1 || true
    fi
  fi

  local sent_quit=0
  local idx=$(( ${#bundle_ids[@]} - 1 ))
  while [ "$idx" -ge 0 ]; do
    bid="${bundle_ids[$idx]}"
    if is_bundle_id_running "$bid"; then
      osascript - "$bid" >/dev/null 2>&1 <<'APPLESCRIPT' || true
on run argv
  tell application id (item 1 of argv) to quit
end run
APPLESCRIPT
      sent_quit=1
    fi
    idx=$((idx - 1))
  done

  if [ "$sent_quit" -eq 0 ]; then
    if [ -n "$app_path" ]; then
      local daemon_pids=()
      local p
      while IFS= read -r p; do
        [ -n "$p" ] && daemon_pids+=("$p")
      done < <(list_app_pids "$app_path" "Contents/MacOS")
      if [ "${#daemon_pids[@]}" -gt 0 ]; then
        terminate_app_pids TERM "${daemon_pids[@]}"
      fi
    else
      osascript - "$app_name" >/dev/null 2>&1 <<'APPLESCRIPT' || true
on run argv
  if application (item 1 of argv) is running then
    tell application (item 1 of argv) to quit
  end if
end run
APPLESCRIPT
    fi
  fi

  local wait_steps="${IGNITION_QUIT_WAIT_STEPS:-25}"
  local term_steps="${IGNITION_QUIT_TERM_STEPS:-10}"
  local attempts=0
  while [ "$attempts" -lt "$wait_steps" ]; do
    if ! is_app_running "$app_name" "$app_path"; then
      break
    fi
    if [ "$sent_quit" -eq 1 ] && [ -n "$app_path" ] && ! has_any_bundle_id_running "$app_path"; then
      sleep 0.2
      break
    fi
    sleep 0.2
    attempts=$((attempts + 1))
  done

  if is_app_running "$app_name" "$app_path"; then
    if [ "$force" -eq 0 ] && has_foreground_bundle_id "$app_path"; then
      return 2
    fi

    if [ -n "$app_path" ]; then
      local remaining_pids=()
      local rp
      while IFS= read -r rp; do
        [ -n "$rp" ] && remaining_pids+=("$rp")
      done < <(list_app_pids "$app_path" "Contents")

      if [ "${#remaining_pids[@]}" -gt 0 ]; then
        terminate_app_pids TERM "${remaining_pids[@]}"
        attempts=0
        while [ "$attempts" -lt "$term_steps" ]; do
          if ! is_app_running "$app_name" "$app_path"; then
            break
          fi
          sleep 0.2
          attempts=$((attempts + 1))
        done
      fi

      if [ "$force" -eq 1 ] && is_app_running "$app_name" "$app_path"; then
        remaining_pids=()
        while IFS= read -r rp; do
          [ -n "$rp" ] && remaining_pids+=("$rp")
        done < <(list_app_pids "$app_path" "Contents")
        if [ "${#remaining_pids[@]}" -gt 0 ]; then
          terminate_app_pids KILL "${remaining_pids[@]}"
          attempts=0
          while [ "$attempts" -lt 5 ]; do
            if ! is_app_running "$app_name" "$app_path"; then
              break
            fi
            sleep 0.2
            attempts=$((attempts + 1))
          done
        fi
      fi
    fi
  fi

  if is_app_running "$app_name" "$app_path"; then
    [ "$force" -eq 0 ] && return 2
    return 1
  fi

  if [ -n "$app_path" ]; then
    local helper_pids=()
    local hp
    while IFS= read -r hp; do
      [ -n "$hp" ] && helper_pids+=("$hp")
    done < <(list_app_pids "$app_path" "Contents")
    if [ "${#helper_pids[@]}" -gt 0 ]; then
      terminate_app_pids TERM "${helper_pids[@]}"
      if [ "$force" -eq 1 ]; then
        sleep 0.2
        helper_pids=()
        while IFS= read -r hp; do
          [ -n "$hp" ] && helper_pids+=("$hp")
        done < <(list_app_pids "$app_path" "Contents")
        [ "${#helper_pids[@]}" -gt 0 ] && terminate_app_pids KILL "${helper_pids[@]}"
      fi
    fi
  fi

  return 0
}

score_app_label_match() {
  local label_lower="$1"
  local q_lower="$2"
  local q_compact="$3"
  local q_stripped="$4"
  local q_stripped_compact="$5"

  local compact
  compact="$(printf '%s' "$label_lower" | tr -d ' _-')"

  if [ "$label_lower" = "$q_lower" ]; then
    return 10
  fi

  if [ -n "$q_stripped" ] && [ "$label_lower" = "$q_stripped" ]; then
    return 11
  fi

  if [[ "$label_lower" == *"$q_lower"* ]] || { [ -n "$q_compact" ] && [[ "$compact" == *"$q_compact"* ]]; }; then
    return 20
  fi

  if [ -n "$q_stripped" ]; then
    if [[ "$label_lower" == *"$q_stripped"* ]] || { [ -n "$q_stripped_compact" ] && [[ "$compact" == *"$q_stripped_compact"* ]]; }; then
      return 20
    fi
  fi

  if [ -z "$q_compact" ]; then
    return 0
  fi

  local initials=""
  local last_word=""
  local word
  local words=()
  IFS=' ' read -r -a words <<<"$label_lower"
  for word in ${words[@]+"${words[@]}"}; do
    [ -z "$word" ] && continue
    initials="${initials}${word:0:1}"
    last_word="$word"
  done
  local initials_plus_last=""
  if [ "${#initials}" -gt 1 ]; then
    initials_plus_last="${initials:0:${#initials}-1}${last_word}"
  fi

  if [ "$q_compact" = "$initials" ] || { [ -n "$initials_plus_last" ] && [[ "$initials_plus_last" == "$q_compact"* ]]; }; then
    return 30
  fi

  return 0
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

  local q_stripped=""
  local q_stripped_compact=""
  case "$q_lower" in
    *" desktop")
      q_stripped="$(trim "${q_lower% desktop}")"
      ;;
    *" app")
      q_stripped="$(trim "${q_lower% app}")"
      ;;
  esac
  if [ "${#q_stripped}" -lt 3 ]; then
    q_stripped=""
  else
    q_stripped_compact="$(printf '%s' "$q_stripped" | tr -d ' _-')"
  fi

  local installed_paths=()
  local exact_matches=()
  local alias_exact_matches=()
  local substring_matches=()
  local fuzzy_matches=()

  local path name lower nested nested_name nested_lower rc best_rc
  while IFS= read -r path; do
    [ -z "$path" ] && continue
    installed_paths+=("$path")
    name="$(basename "$path" .app)"
    lower="$(to_lower "$name")"

    rc=0
    score_app_label_match "$lower" "$q_lower" "$q_compact" "$q_stripped" "$q_stripped_compact" || rc=$?
    best_rc="$rc"

    if [ "$best_rc" -ne 10 ] && [ -d "$path/Contents/MacOS" ]; then
      for nested in "$path/Contents/MacOS/"*.app; do
        [ -d "$nested" ] || continue
        nested_name="$(basename "$nested" .app)"
        nested_lower="$(to_lower "$nested_name")"
        rc=0
        score_app_label_match "$nested_lower" "$q_lower" "$q_compact" "$q_stripped" "$q_stripped_compact" || rc=$?
        if [ "$rc" -eq 10 ]; then
          best_rc=11
          break
        elif [ "$rc" -gt 0 ] && { [ "$best_rc" -eq 0 ] || [ "$rc" -lt "$best_rc" ]; }; then
          best_rc="$rc"
        fi
      done
    fi

    case "$best_rc" in
      10) exact_matches+=("$name") ;;
      11) alias_exact_matches+=("$name") ;;
      20) substring_matches+=("$name") ;;
      30) fuzzy_matches+=("$name") ;;
    esac
  done < <(list_installed_apps)

  if [ "${#exact_matches[@]}" -gt 0 ]; then
    printf '%s\n' "${exact_matches[@]}" | awk '!seen[$0]++'
    return 0
  fi

  if [ "${#alias_exact_matches[@]}" -gt 0 ]; then
    printf '%s\n' "${alias_exact_matches[@]}" | awk '!seen[$0]++'
    return 0
  fi

  if [ "${#substring_matches[@]}" -eq 0 ] && [ "${#fuzzy_matches[@]}" -eq 0 ] && command -v plutil >/dev/null 2>&1; then
    local plist plist_label key
    for path in ${installed_paths[@]+"${installed_paths[@]}"}; do
      plist="$path/Contents/Info.plist"
      [ -f "$plist" ] || continue
      name="$(basename "$path" .app)"
      for key in CFBundleDisplayName CFBundleName; do
        plist_label="$(plutil -extract "$key" raw -o - "$plist" 2>/dev/null || true)"
        [ -n "$plist_label" ] || continue
        rc=0
        score_app_label_match "$(to_lower "$plist_label")" "$q_lower" "$q_compact" "$q_stripped" "$q_stripped_compact" || rc=$?
        if [ "$rc" -eq 10 ] || [ "$rc" -eq 11 ] || [ "$rc" -eq 20 ]; then
          substring_matches+=("$name")
          break
        elif [ "$rc" -eq 30 ]; then
          fuzzy_matches+=("$name")
          break
        fi
      done
    done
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
