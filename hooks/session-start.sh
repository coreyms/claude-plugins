#!/usr/bin/env bash
#
# Runs at Claude Code session start (registered by the shellshare plugin's
# hooks/hooks.json). Two jobs, both idempotent and non-fatal:
#   1) Put `shellshare` on the user's PATH by symlinking the bundled script.
#   2) Check that tmux is installed and nudge the user if it isn't.
#
# We never exit non-zero: a missing dependency should warn, not block the session.

set -uo pipefail

# CLAUDE_PLUGIN_ROOT is provided by Claude Code when running plugin hooks.
# Fall back to resolving relative to this script if run standalone.
ROOT="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
SCRIPT="$ROOT/bin/shellshare.sh"
BIN_DIR="$HOME/.local/bin"

# 1) Install the CLI onto PATH (idempotent).
if [ -f "$SCRIPT" ]; then
  chmod +x "$SCRIPT" 2>/dev/null || true
  mkdir -p "$BIN_DIR"
  ln -sf "$SCRIPT" "$BIN_DIR/shellshare"
fi

# 2) Dependency + PATH diagnostics (printed into session context as a nudge).
if command -v tmux >/dev/null 2>&1; then
  echo "shellshare ready — 'shellshare' on PATH ($BIN_DIR/shellshare), tmux $(tmux -V 2>/dev/null | awk '{print $2}') detected."
else
  echo "shellshare installed, but TMUX IS MISSING. Install it to use shared terminals:"
  echo "    brew install tmux        # macOS"
  echo "    sudo apt-get install tmux  # Debian/Ubuntu"
fi

case ":$PATH:" in
  *":$BIN_DIR:"*) : ;;
  *) echo "note: $BIN_DIR is not on your PATH — add it to your shell profile, or call the tool via $SCRIPT" ;;
esac

exit 0
