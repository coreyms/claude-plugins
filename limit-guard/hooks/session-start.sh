#!/usr/bin/env bash
#
# Bootstraps the resolver shim at session start.
#
# ${CLAUDE_PLUGIN_ROOT} is expanded for hooks but NOT for a slash command's `!`
# pre-execution, so the commands cannot reach the plugin's own scripts by path.
# They go through $HOME/.claude/limit-guard/run.sh instead, which is a fixed
# location that also survives plugin upgrades - but something has to write it,
# and only a hook has the variable needed to find it. This is that something.
#
# Writes the shim and the CLI. Never touches settings.json (that is what
# /limit-guard:install is for), and never fails a session.

set -uo pipefail

ROOT="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
[ -f "$ROOT/scripts/limitguard" ] || exit 0
bash "$ROOT/scripts/limitguard" bootstrap 2>/dev/null || true
exit 0
