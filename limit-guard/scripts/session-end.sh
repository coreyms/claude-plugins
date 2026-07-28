#!/usr/bin/env bash
# SessionEnd hook — release a parked sleeper.
#
# A sleeper is a detached child. If the session is quit while one is parked it
# would otherwise survive, wake hours later, and exit 2 into a session that no
# longer exists.
#
# The state directory is shared by every session on the machine, so this hook
# fires in sessions that have nothing to do with the parked sleeper. Quitting an
# unrelated window must not kill the overnight run in another one — that is the
# exact failure this plugin exists to prevent — so only the session that armed
# the sleeper is allowed to release it.

set -uo pipefail
# shellcheck source=./lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

input=$(cat 2>/dev/null || true)

[ -f "$LG_ARMED" ] || exit 0
lg_has_jq || exit 0

ending=$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null)
owner=$(jq -r '.session_id // empty' "$LG_ARMED" 2>/dev/null)

# Leave someone else's sleeper alone. When the owner is unknown the marker
# predates this check, so fall through and clean it up.
if [ -n "$owner" ] && [ "$ending" != "$owner" ]; then
  exit 0
fi

pid=$(jq -r '.pid // empty' "$LG_ARMED" 2>/dev/null)
if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
  kill "$pid" 2>/dev/null || true
  lg_log "session ended — killed its parked sleeper (pid $pid)"
fi
rm -f "$LG_ARMED" 2>/dev/null
exit 0
