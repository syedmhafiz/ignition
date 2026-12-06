#!/usr/bin/env bash
# Optional installer: links 'ignite' into ~/.local/bin so it can be run from any folder.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_DIR="${1:-$HOME/.local/bin}"

mkdir -p "$TARGET_DIR"
ln -sf "$SCRIPT_DIR/bin/ignite" "$TARGET_DIR/ignite"
printf "Linked %s/ignite -> %s/bin/ignite\n" "$TARGET_DIR" "$SCRIPT_DIR"

case ":$PATH:" in
  *":$TARGET_DIR:"*)
    printf "'%s' is already in your PATH. Try: ignite help\n" "$TARGET_DIR"
    ;;
  *)
    printf "\nNote: '%s' is not in your PATH yet. Add this to ~/.zshrc:\n" "$TARGET_DIR"
    printf "  export PATH=\"%s:\$PATH\"\n" "$TARGET_DIR"
    ;;
esac
