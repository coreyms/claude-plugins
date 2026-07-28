#!/usr/bin/env bash
# StopFailure hook, matcher "rate_limit" — the reactive path.
#
# This fires when the limit was hit *mid-turn*, so there was no Stop event and
# no chance to park cleanly. Claude Code documents StopFailure as fire-and-
# forget: "Output and exit code are ignored." It cannot block, cannot rewake,
# cannot revive the dead turn. All it can honestly do is record what happened,
# tell you, and — only if you opt in — arrange a headless continuation.
#
# The headless path is off by default because it starts a real billed run with
# nobody watching, and it resumes into `claude -p`, not your live terminal.

set -uo pipefail
# shellcheck source=./lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

input=$(cat 2>/dev/null || true)
lg_has_jq || exit 0

session_id=$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null)
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)

printf '%s' "$input" | jq -c --argjson now "$(lg_now)" \
  '{at:$now, session_id:.session_id, cwd:.cwd, transcript_path:.transcript_path,
    error:.error, error_details:.error_details}' >"$LG_FAILURE" 2>/dev/null

lg_log "StopFailure(rate_limit) mid-turn in session ${session_id:-?} — the proactive guard did not catch this"
lg_notify "limit-guard" "Usage limit hit mid-turn. The live session cannot be resumed automatically."

[ "$(lg_cfg headlessResume false)" = "true" ] || exit 0
[ -n "$session_id" ] && [ -n "$cwd" ] || exit 0
command -v claude >/dev/null 2>&1 || exit 0

# Wait out the window, then continue the same conversation headlessly. Uses the
# last known reset time; falls back to a flat delay when no sample exists.
reset=$(lg_sample '.five_hour.resets_at')
grace=$(lg_cfg resumeGraceSeconds 90)
if [ -n "$reset" ]; then
  delay=$(( reset + grace - $(lg_now) ))
else
  delay=$(lg_cfg headlessFallbackDelaySeconds 3600)
fi
[ "$delay" -lt 60 ] 2>/dev/null && delay=60

prompt=$(lg_cfg headlessPrompt "The usage limit that interrupted the previous turn has reset. Continue the task that was in progress. No human is watching; do not ask for confirmation.")

lg_log "headless resume armed: sleeping ${delay}s then \`claude -p --resume ${session_id}\`"
LG_PROMPT="$prompt" LG_SID="$session_id" LG_CWD="$cwd" LG_DELAY="$delay" \
nohup bash -c '
  sleep "$LG_DELAY"
  cd "$LG_CWD" || exit 0
  claude -p --resume "$LG_SID" "$LG_PROMPT"
' >>"$LG_HOME/headless-resume.log" 2>&1 &
disown 2>/dev/null || true

exit 0
