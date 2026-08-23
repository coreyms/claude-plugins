#!/usr/bin/env bash
# SessionEnd hook — release this session's detached children.
#
# Two of them: the parked sleeper, and the keeper holding sleep off during a
# resumed run. Both outlive the hook that started them. A sleeper left behind
# would wake hours later and exit 2 into a session that no longer exists; a
# keeper left behind would hold the machine awake for work that has stopped.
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
lg_has_jq || exit 0

ending=$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null)

# release <marker> <what> — kill the process a marker owns, but only if this
# session is the one that started it. When the owner is unknown the marker
# predates this check, so fall through and clean it up.
release() {
  local marker="$1" what="$2" owner pid
  [ -f "$marker" ] || return 0
  owner=$(jq -r '.session_id // empty' "$marker" 2>/dev/null)
  if [ -n "$owner" ] && [ "$ending" != "$owner" ]; then
    return 0
  fi
  pid=$(jq -r '.pid // empty' "$marker" 2>/dev/null)
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    kill "$pid" 2>/dev/null || true
    lg_log "session ended — killed its $what (pid $pid)"
  fi
  rm -f "$marker" 2>/dev/null
}

release "$LG_ARMED" "parked sleeper"
# The keeper is holding the machine awake for work that just stopped existing.
release "$LG_KEEPER" "sleep keeper"
exit 0
