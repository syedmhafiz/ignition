# Ignition (`ignite`)

> Boot your entire macOS workspace with one word. Zero-bloat, profile-based CLI application launcher built in portable Bash.

Stop clicking through Dock icons every morning. **Ignition** lets you group your macOS applications under named profile keywords (`work`, `dev`, `design`, `focus`) and launch, inspect, or quit an entire app stack from your terminal.

```text
$ ignite init
Profile keyword: work
App 1 (leave empty to save): vscode
  Use 'Visual Studio Code'? [Y/n]: y
  + Visual Studio Code
App 2 (leave empty to save): slack
  + Slack
App 3 (leave empty to save): chrome
  Use 'Google Chrome'? [Y/n]: y
  + Google Chrome
App 4 (leave empty to save): 
Saved profile 'work' (3 apps). Run: ignite work

$ ignite work
Igniting 'work'...
  [opened]  Visual Studio Code
  [skip]    Slack (already running)
  [opened]  Google Chrome
```

---

## Features

- **Profile Keywords** — Group multiple apps under a keyword and launch them in exact saved order (`ignite work`, or stack profiles with `ignite vpn work`).
- **Smart Fuzzy Discovery** — Type `vscode`, `chrome`, or `iterm` during `init` / `add`; Ignition scans `/Applications`, `~/Applications`, and `/System/Applications` (including symlinked Cryptexes/Cask apps like `Safari.app`).
- **Already-Running Detection** — Uses native macOS `lsappinfo` bundle-ID checks (~2ms, zero TCC permission popups, works accurately with Electron apps) to skip apps that are already open.
- **Background Mode (`-b`)** — Launch your stack via `open -g` without stealing focus from your terminal.
- **Verified Shutdown (`ignite quit`)** — Gracefully quits running apps (including split-bundle apps like Docker Desktop and background menu-bar helpers), waits to confirm exit, and supports `--force` (`-f`) for stubborn apps.
- **Dotfile-Friendly JSON Config** — Human-editable `~/.config/ignition/config.json` that preserves symlinks (GNU Stow / chezmoi friendly).
- **Portable macOS Bash 3.2** — Works out of the box with Apple's built-in `/bin/bash` and macOS tools.

---

## Requirements

- **macOS** (`open`, `plutil`, `osascript`, `lsappinfo` — all pre-installed)
- **`jq`** — Pre-installed on **macOS 15 (Sequoia)+**, or install on older macOS via `brew install jq`

Run `./bin/ignite doctor` anytime to verify your environment.

---

## Installation

Clone the repository and link `ignite` into `~/.local/bin`:

```bash
git clone https://github.com/syedmhafiz/ignition.git
cd ignition
./install.sh
```

If `~/.local/bin` is not in your `PATH` yet, `install.sh` will print the `export PATH="$HOME/.local/bin:$PATH"` line to add to `~/.zshrc`.

### Uninstall

```bash
rm -f ~/.local/bin/ignite
rm -rf ~/.config/ignition   # optional: remove saved profiles
```

---

## Usage

| Command | Description |
| :--- | :--- |
| `ignite <keyword...>` | Launch all apps in one or more profiles (skips already-running apps) |
| `ignite init` | Interactive step-by-step wizard to create or overwrite a profile |
| `ignite list [keyword]` | List all saved profiles and their apps (alias: `ls`) |
| `ignite add <keyword> [app...]` | Add app(s) via CLI arguments or interactive prompt |
| `ignite remove <keyword> [app...]` | Remove specific app(s) from a profile, or delete the profile (alias: `rm`) |
| `ignite status [keyword]` | Show `[running]`, `[stopped]`, or `[missing]` state for configured apps |
| `ignite quit <keyword> [-y] [-f]` | Gracefully quit running apps in a profile, or `-f` to force (alias: `stop`) |
| `ignite doctor` | Validate macOS dependencies, JSON schema, and app paths on disk |

### Launch Flags

| Flag | Effect |
| :--- | :--- |
| `-b`, `--background` | Open apps in the background without stealing window focus (`open -g`) |
| `-f`, `--force` | Open/focus apps even if they are already running |
| `-n`, `--dry-run` | Print the `open` commands that would run without launching anything |

### Quit Flags

| Flag | Effect |
| :--- | :--- |
| `-y`, `--yes` | Skip confirmation prompt |
| `-f`, `--force` | Force terminate apps that remain running after graceful quit |
| `-n`, `--dry-run` | Print running apps that would be quit without closing anything |

### Examples

```bash
# Create your 'work' profile interactively
ignite init

# Launch 'work' in the background so your terminal keeps focus
ignite work --background

# Launch multiple profiles in sequence (e.g., VPN/Docker first, then IDE/Chat)
ignite infra work

# Preview what would launch without opening anything
ignite work --dry-run

# Add Docker and Postman to 'work'
ignite add work Docker Postman

# Check which 'work' apps are currently running
ignite status work

# Gracefully close all running apps in 'work' at the end of the day
ignite quit work

# Remove Postman from 'work', or delete an old profile altogether
ignite remove work Postman
ignite remove old-profile -y
```

---

## Configuration

Profiles live in `~/.config/ignition/config.json` (respects `$XDG_CONFIG_HOME` or a custom `$IGNITION_CONFIG` path):

```json
{
  "version": 1,
  "profiles": {
    "work": [
      "Visual Studio Code",
      "Slack",
      "Google Chrome"
    ]
  }
}
```

Apps are launched in the exact array order listed. You can edit this file directly and run `ignite doctor` to validate it.

### Environment Variables

- `IGNITION_CONFIG` — Override the path to `config.json`
- `IGNITION_APP_DIRS` — Colon-separated list of custom `.app` directories to scan instead of the default macOS application folders
- `NO_COLOR` — Disable ANSI color output when set

---

## Security & Privacy

Ignition is transparent, local-only Bash that you can audit in minutes:

- **100% Offline & Zero Telemetry** — Makes zero network requests and collects no analytics or usage data.
- **No `sudo` or System Modification** — Runs strictly under your user account (`ps -U "$(id -u)"`) and never touches root daemons, system files, or other users' processes.
- **Minimal File Scope** — Reads only app bundle metadata (`Info.plist`) in `Applications` folders and `~/.config/ignition/config.json`. Never touches personal folders (`~/Documents`, `~/Desktop`), `~/Library`, or Keychain.
- **No Invasive macOS Permissions** — Requires **no** Full Disk Access or Accessibility permissions. When running `ignite quit`, macOS may show a standard one-time *"Terminal wants to control \<App\>"* AppleEvents prompt.

---

## Project Structure & Development

```text
ignition/
├── bin/
│   └── ignite              # Entrypoint: resolves symlinks & lazy-loads commands
├── lib/
│   ├── core.sh             # Config I/O, schema validation, terminal formatting
│   ├── macos.sh            # .app discovery, fuzzy matcher, lsappinfo/osascript hooks
│   └── commands/           # Modular subcommands (init, launch, list, add, remove, status, quit, doctor)
├── install.sh              # Symlinks bin/ignite into ~/.local/bin
├── tests/
│   └── test_ignite.sh      # Sandboxed integration test suite
└── LICENSE
```

Run the test suite and linter locally:

```bash
./tests/test_ignite.sh
shellcheck -x bin/ignite lib/*.sh lib/commands/*.sh install.sh tests/test_ignite.sh
```

---

## License

Released under the [MIT License](./LICENSE).
