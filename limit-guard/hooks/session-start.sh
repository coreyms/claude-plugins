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
# /limit-guard:install is for), and never fails a session. Also starts the
# sleep keeper when keepAwakeWhileActive is on.

set -uo pipefail

ROOT="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
[ -f "$ROOT/scripts/limitguard" ] || exit 0

input=$(cat 2>/dev/null || true)
bash "$ROOT/scripts/limitguard" bootstrap 2>/dev/null || true

# Opt-in: hold off idle sleep for the whole session, not just around a park.
#
# Off by default, because it means opening a Claude session keeps the machine
# awake — right for an unattended overnight run, wrong for everyday use. The
# keeper releases itself once the session goes quiet either way.
# shellcheck source=../scripts/lib.sh
. "$ROOT/scripts/lib.sh" 2>/dev/null || exit 0
if [ "$(lg_cfg keepAwakeWhileActive false)" = "true" ]; then
  sid=$(printf '%s' "$input" | { lg_has_jq && jq -r '.session_id // empty' 2>/dev/null || true; })
  tp=$(printf '%s' "$input" | { lg_has_jq && jq -r '.transcript_path // empty' 2>/dev/null || true; })
  lg_enabled && lg_keep_awake "$sid" "$tp" "keepAwakeWhileActive"
fi
exit 0
