#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IGNITE="$SCRIPT_DIR/bin/ignite"

TMP_ROOT="$(mktemp -d)"
SPAWNED_PIDS=()
cleanup() {
  local p
  for p in ${SPAWNED_PIDS[@]+"${SPAWNED_PIDS[@]}"}; do
    kill -KILL "$p" >/dev/null 2>&1 || true
  done
  rm -rf "$TMP_ROOT"
}
trap cleanup EXIT

APPS_DIR="$TMP_ROOT/Applications"
CRYPTEX_DIR="$TMP_ROOT/Cryptexes"
mkdir -p \
  "$APPS_DIR/Slack.app/Contents" \
  "$APPS_DIR/Visual Studio Code.app/Contents" \
  "$APPS_DIR/Google Chrome.app/Contents" \
  "$APPS_DIR/Google Drive.app/Contents" \
  "$APPS_DIR/My [Dev] App.app/Contents" \
  "$APPS_DIR/Docker.app/Contents/MacOS/Docker Desktop.app/Contents" \
  "$APPS_DIR/iTerm.app/Contents" \
  "$APPS_DIR/Finder.app/Contents" \
  "$CRYPTEX_DIR/Safari.app/Contents"

ln -s "$CRYPTEX_DIR/Safari.app" "$APPS_DIR/Safari.app"

make_plist() {
  local dir="$1"
  local bundle_id="$2"
  cat >"$dir/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key>
  <string>${bundle_id}</string>
</dict>
</plist>
EOF
}

make_plist "$APPS_DIR/Slack.app" "com.tinyspeck.slackmacgap.fake"
make_plist "$APPS_DIR/Visual Studio Code.app" "com.microsoft.VSCode.fake"
make_plist "$APPS_DIR/Google Chrome.app" "com.google.Chrome.fake"
make_plist "$APPS_DIR/Google Drive.app" "com.google.drivefs.fake"
make_plist "$APPS_DIR/My [Dev] App.app" "com.example.devapp.fake"
make_plist "$APPS_DIR/Docker.app" "com.docker.docker.fake"
make_plist "$APPS_DIR/Docker.app/Contents/MacOS/Docker Desktop.app" "com.electron.dockerdesktop.fake"
cat >"$APPS_DIR/iTerm.app/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key>
  <string>com.googlecode.iterm2.fake</string>
  <key>CFBundleName</key>
  <string>iTerm2</string>
</dict>
</plist>
EOF
make_plist "$CRYPTEX_DIR/Safari.app" "com.apple.Safari.fake"
# Finder is always running on macOS — useful to verify [running] / [skip] detection
make_plist "$APPS_DIR/Finder.app" "com.apple.finder"

mkdir -p "$TMP_ROOT/dotfiles"
ln -s "$TMP_ROOT/dotfiles/config.json" "$TMP_ROOT/config.json"
export IGNITION_CONFIG="$TMP_ROOT/config.json"
export IGNITION_APP_DIRS="$APPS_DIR"
export NO_COLOR=1

pass=0
assert_contains() {
  local haystack="$1"
  local needle="$2"
  local label="$3"
  if [[ "$haystack" != *"$needle"* ]]; then
    printf "FAIL: %s\n  Expected output to contain: %s\n  Actual output:\n%s\n" "$label" "$needle" "$haystack" >&2
    exit 1
  fi
  pass=$((pass + 1))
}

# 1. Reserved keyword rejected, punctuation-only input ignored, symlinked Safari.app discovered, and non-alphabetical order preserved
init_out="$(printf 'list\nwork\n-\n.app\nvscode\ny\nslack\nsafari\ngoogle\n1\n\n' | "$IGNITE" init 2>&1)"
assert_contains "$init_out" "reserved command name" "rejects reserved keyword"
assert_contains "$init_out" "No installed application matching '-'" "rejects punctuation-only dash query"
assert_contains "$init_out" "No installed application matching '.app'" "rejects bare .app query"
assert_contains "$init_out" "Use 'Visual Studio Code'?" "fuzzy matches vscode"
assert_contains "$init_out" "Saved profile 'work' (4 apps)" "saves profile via init including symlinked Safari"

# 2. List output & insertion-order preservation (Visual Studio Code -> Slack -> Safari -> Google Chrome, NOT alphabetical)
list_out="$("$IGNITE" list work)"
assert_contains "$list_out" "Safari" "lists symlinked Safari"
order_joined="$(jq -r '.profiles.work | join(" -> ")' "$IGNITION_CONFIG")"
assert_contains "$order_joined" "Visual Studio Code -> Slack -> Safari -> Google Chrome" "preserves exact insertion launch order"

# Bracket/glob characters in app names match safely without pathname expansion
bracket_out="$("$IGNITE" add work "[dev]" </dev/null)"
assert_contains "$bracket_out" "My [Dev] App" "handles glob characters in app names safely"
"$IGNITE" remove work "My [Dev] App" -y >/dev/null

# 3. Duplicate add detection & symlink config preservation
dup_out="$("$IGNITE" add work Slack </dev/null)"
assert_contains "$dup_out" "'Slack' is already in 'work'" "reports duplicate app on add"
assert_contains "$dup_out" "No changes made" "skips config write when only duplicates added"

if [ ! -L "$IGNITION_CONFIG" ]; then
  printf "FAIL: expected config symlink %s to remain intact\n" "$IGNITION_CONFIG" >&2
  exit 1
fi
pass=$((pass + 1))

# Add running app (Finder) to verify skip vs force behavior
"$IGNITE" add work Finder </dev/null >/dev/null

# 4. Dry-run launch skips already-running Finder, opens stopped fake apps
launch_out="$("$IGNITE" work --dry-run)"
assert_contains "$launch_out" "[skip]    Finder (already running)" "skips already running app"
assert_contains "$launch_out" "[dry-run] open -a $APPS_DIR/Slack.app" "dry-run opens Slack"

# 5. Background + force flags
bg_out="$("$IGNITE" work -b -f --dry-run)"
assert_contains "$bg_out" "[dry-run] open -g -a $APPS_DIR/Finder.app" "force + background opens Finder with -g"

# 6. Status command
status_out="$("$IGNITE" status work)"
assert_contains "$status_out" "[running] Finder" "status detects running Finder"
assert_contains "$status_out" "[stopped] Slack" "status detects stopped fake Slack"

# 7. Doctor command (healthy, then missing app)
doc_out="$("$IGNITE" doctor)"
assert_contains "$doc_out" "All checks passed." "doctor passes when healthy"

# 8. Quit dry-run
quit_out="$("$IGNITE" quit work -n)"
assert_contains "$quit_out" "[dry-run] quit Finder" "quit dry-run targets running app"
assert_contains "$quit_out" "[skip]    Slack (not running)" "quit skips stopped app"

# 9. Remove specific app, then entire profile
"$IGNITE" remove work Finder -y >/dev/null
after_rm="$("$IGNITE" list work)"
if [[ "$after_rm" == *"Finder"* ]]; then
  printf "FAIL: Finder should have been removed\n" >&2
  exit 1
fi
pass=$((pass + 1))

"$IGNITE" remove work -y >/dev/null
empty_out="$("$IGNITE" list)"
assert_contains "$empty_out" "No profiles configured yet" "removes entire profile"

# 10. Symlink execution from an outside directory resolves lib/ cleanly
mkdir -p "$TMP_ROOT/fake-bin"
ln -s "$IGNITE" "$TMP_ROOT/fake-bin/ignite"
symlink_out="$(cd "$TMP_ROOT" && "$TMP_ROOT/fake-bin/ignite" version)"
assert_contains "$symlink_out" "ignite v" "symlink resolves lib/ from outside directory"

# 11. Docker Desktop split-bundle fuzzy match (quoted & unquoted), CFBundleName fallback, and multi-app add
printf '{"version":1,"profiles":{}}\n' >"$TMP_ROOT/dotfiles/config.json"
dd_quoted="$("$IGNITE" add dev "docker desktop" </dev/null)"
assert_contains "$dd_quoted" "+ Docker" "matches quoted 'docker desktop' to Docker.app"

rm_dd="$("$IGNITE" remove dev docker desktop -y)"
assert_contains "$rm_dd" "- Docker" "removes Docker via unquoted 'docker desktop'"

dd_unquoted="$("$IGNITE" add dev docker desktop </dev/null)"
assert_contains "$dd_unquoted" "+ Docker" "coalesces unquoted 'ignite add dev docker desktop' to Docker"

iterm_out="$("$IGNITE" add dev iterm2 </dev/null)"
assert_contains "$iterm_out" "+ iTerm" "matches CFBundleName iTerm2 to iTerm.app"

multi_sep="$("$IGNITE" add dev Slack Safari </dev/null)"
assert_contains "$multi_sep" "+ Slack" "adds multiple distinct apps (Slack)"
assert_contains "$multi_sep" "+ Safari" "adds multiple distinct apps (Safari)"

unquoted_vsc="$("$IGNITE" add dev visual studio code </dev/null)"
assert_contains "$unquoted_vsc" "+ Visual Studio Code" "coalesces unquoted 3-word app name"

# Manual "Docker Desktop" entry in config resolves cleanly to parent Docker.app
printf '{"version":1,"profiles":{"manual":["Docker Desktop"]}}\n' >"$TMP_ROOT/dotfiles/config.json"
manual_doc="$("$IGNITE" doctor)"
assert_contains "$manual_doc" "manual -> Docker Desktop ($APPS_DIR/Docker.app)" "resolves nested app name in config to parent .app"

# 12. Split-bundle running state (outer stopped, nested Contents/MacOS/*.app running)
mkdir -p "$APPS_DIR/SplitSuite.app/Contents/MacOS/SplitSuite Desktop.app/Contents"
make_plist "$APPS_DIR/SplitSuite.app" "com.example.splitsuite.outer.fake"
make_plist "$APPS_DIR/SplitSuite.app/Contents/MacOS/SplitSuite Desktop.app" "com.apple.finder"
"$IGNITE" add splitprof SplitSuite </dev/null >/dev/null
split_status="$("$IGNITE" status splitprof)"
assert_contains "$split_status" "[running] SplitSuite" "detects running nested Contents/MacOS/*.app bundle"

# 13. Verified quit terminates background daemon + orphaned Contents/Frameworks helper
export IGNITION_QUIT_WAIT_STEPS=2
export IGNITION_QUIT_TERM_STEPS=3
mkdir -p \
  "$APPS_DIR/BgWorker.app/Contents/MacOS" \
  "$APPS_DIR/BgWorker.app/Contents/Frameworks"
make_plist "$APPS_DIR/BgWorker.app" "com.example.bgworker.fake"
cp /bin/sleep "$APPS_DIR/BgWorker.app/Contents/MacOS/BgWorker"
cp /bin/sleep "$APPS_DIR/BgWorker.app/Contents/Frameworks/BgWorker Helper"
if command -v codesign >/dev/null 2>&1; then
  codesign -s - -f "$APPS_DIR/BgWorker.app/Contents/MacOS/BgWorker" >/dev/null 2>&1
  codesign -s - -f "$APPS_DIR/BgWorker.app/Contents/Frameworks/BgWorker Helper" >/dev/null 2>&1
fi

"$APPS_DIR/BgWorker.app/Contents/MacOS/BgWorker" 60 &
bg_main_pid=$!
SPAWNED_PIDS+=("$bg_main_pid")
"$APPS_DIR/BgWorker.app/Contents/Frameworks/BgWorker Helper" 60 &
bg_helper_pid=$!
SPAWNED_PIDS+=("$bg_helper_pid")
sleep 0.2

"$IGNITE" add bgprof BgWorker </dev/null >/dev/null
bg_status_before="$("$IGNITE" status bgprof)"
assert_contains "$bg_status_before" "[running] BgWorker" "detects running background binary in Contents/MacOS"

bg_quit_out="$("$IGNITE" quit bgprof -y)"
assert_contains "$bg_quit_out" "[quit]    BgWorker" "quits background binary cleanly"

bg_status_after="$("$IGNITE" status bgprof)"
assert_contains "$bg_status_after" "[stopped] BgWorker" "verifies background binary is stopped immediately after quit"

sleep 0.2
if kill -0 "$bg_main_pid" 2>/dev/null || kill -0 "$bg_helper_pid" 2>/dev/null; then
  printf "FAIL: expected both BgWorker main (%s) and helper (%s) PIDs to be terminated\n" "$bg_main_pid" "$bg_helper_pid" >&2
  exit 1
fi
pass=$((pass + 1))

# 14. Stubborn process ignoring SIGTERM reports [busy] without -f, and terminates with -f (--force)
mkdir -p "$APPS_DIR/Stubborn.app/Contents/MacOS"
make_plist "$APPS_DIR/Stubborn.app" "com.example.stubborn.fake"
mkfifo "$TMP_ROOT/stubborn.fifo"
cat >"$APPS_DIR/Stubborn.app/Contents/MacOS/Stubborn" <<EOF
#!/bin/sh
trap '' TERM
exec 3<>"$TMP_ROOT/stubborn.fifo"
read _ <&3
EOF
chmod +x "$APPS_DIR/Stubborn.app/Contents/MacOS/Stubborn"
"$APPS_DIR/Stubborn.app/Contents/MacOS/Stubborn" &
stub_pid=$!
SPAWNED_PIDS+=("$stub_pid")
sleep 0.2

"$IGNITE" add stubprof Stubborn </dev/null >/dev/null
busy_out="$("$IGNITE" quit stubprof -y 2>&1 || true)"
assert_contains "$busy_out" "[busy]    Stubborn" "reports [busy] when app refuses graceful quit without -f"

force_dry="$("$IGNITE" quit stubprof -f -n)"
assert_contains "$force_dry" "[dry-run] force-quit Stubborn" "dry-run supports -f/--force"

force_out="$("$IGNITE" quit stubprof -y -f)"
assert_contains "$force_out" "[quit]    Stubborn" "force-quits stubborn app with -f"

stub_status_after="$("$IGNITE" status stubprof)"
assert_contains "$stub_status_after" "[stopped] Stubborn" "stubborn app is stopped after quit -f"

# 15. Invalid schema (string instead of array) caught by doctor
printf '{"version":1,"profiles":{"broken":"Slack"}}\n' >"$TMP_ROOT/dotfiles/config.json"
bad_doc="$("$IGNITE" doctor 2>&1 || true)"
assert_contains "$bad_doc" "invalid 'profiles' schema" "doctor catches non-array profile schema"

printf "All %d assertions passed!\n" "$pass"
