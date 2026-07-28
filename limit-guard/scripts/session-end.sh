#!/usr/bin/env bash
# SessionEnd hook — release a parked sleeper.
#
# A sleeper is a detached child. If the session is quit while one is parked it
# would otherwise survive, wake hours later, and exit 2 into a session that no
# longer exists.

set -uo pipefail
# shellcheck source=./lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

[ -f "$LG_ARMED" ] || exit 0
lg_has_jq || exit 0

pid=$(jq -r '.pid // empty' "$LG_ARMED" 2>/dev/null)
if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
  kill "$pid" 2>/dev/null || true
  lg_log "session ended — killed parked sleeper (pid $pid)"
fi
rm -f "$LG_ARMED" 2>/dev/null
exit 0
