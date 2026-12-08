#!/usr/bin/env bash
# StopFailure hook, matcher "rate_limit" — the reactive path.
#
# This fires when the limit was hit *mid-turn*, so there was no Stop event and
# no chance to park cleanly. Claude Code documents StopFailure as fire-and-
# forget: "Output and exit code are ignored." It cannot block, cannot rewake,
# cannot revive the dead turn. All it can honestly do is record what happened,
# tell you, and — only if you opt in — arrange a headless continuation.
#
# Since Claude Code 2.1.234 the live session is usually not lost: the built-in
# "Continue automatically at usage limit" setting waits and continues it. This
# hook cannot see whether that is happening, so the notice says "if".
#
# The headless path is off by default because it starts a real billed run with
# nobody watching, and it resumes into `claude -p`, not your live terminal. It
# is for setups where the built-in is off; with both on, two processes end up
# continuing one conversation.

set -uo pipefail
# shellcheck source=./lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

input=$(cat 2>/dev/null || true)
lg_has_jq || exit 0

session_id=$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null)
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)

# One notice per limit hit, not per event. StopFailure can fire a dozen times in
# a few minutes for one session (background agents each failing in turn), so
# stay quiet while the previous record is for this session and still recent.
# Every event is still logged.
prev_sid=$(jq -r '.session_id // empty' "$LG_FAILURE" 2>/dev/null)
prev_at=$(jq -r '.at // 0' "$LG_FAILURE" 2>/dev/null)
quiet=""
if [ -n "$session_id" ] && [ "$prev_sid" = "$session_id" ] \
   && [ $(( $(lg_now) - ${prev_at:-0} )) -lt 600 ] 2>/dev/null; then
  quiet=1
fi

printf '%s' "$input" | jq -c --argjson now "$(lg_now)" \
  '{at:$now, session_id:.session_id, cwd:.cwd, transcript_path:.transcript_path,
    error:.error, error_details:.error_details}' >"$LG_FAILURE" 2>/dev/null

lg_log "StopFailure(rate_limit) mid-turn in session ${session_id:-?} — the proactive guard did not catch this"
[ -n "$quiet" ] || lg_notify "limit-guard" "Usage limit hit mid-turn. Claude Code's auto-continue will resume the session if that setting is on."

# `limitguard off` promises no auto-resume, and that includes this one.
lg_enabled || exit 0
[ "$(lg_cfg headlessResume false)" = "true" ] || exit 0
[ -n "$session_id" ] && [ -n "$cwd" ] || exit 0
command -v claude >/dev/null 2>&1 || exit 0

# One headless run per session. StopFailure is not a once-per-limit event: a
# session with background agents can fire it many times in a few minutes, and
# each one used to arm its own `claude -p --resume` on the same conversation.
# The marker is created with noclobber so two hooks landing in the same second
# cannot both win, and it holds the pid of whatever currently owns the run, so
# a marker left behind by a killed process is recognised as stale.
marker="$LG_HOME/headless-$(printf '%s' "$session_id" | tr -cd 'A-Za-z0-9_-').pid"
claim() { ( set -o noclobber; printf '%s' "$$" >"$marker" ) 2>/dev/null; }
if ! claim; then
  owner=$(cat "$marker" 2>/dev/null)
  if [ -n "$owner" ] && kill -0 "$owner" 2>/dev/null; then
    lg_log "headless resume already armed for session ${session_id} (pid ${owner}), not arming another"
    exit 0
  fi
  rm -f "$marker" 2>/dev/null
  claim || exit 0
fi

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
LG_PROMPT="$prompt" LG_SID="$session_id" LG_CWD="$cwd" LG_DELAY="$delay" LG_MARK="$marker" \
nohup bash -c '
  trap "rm -f \"\$LG_MARK\" 2>/dev/null" EXIT
  sleep "$LG_DELAY"
  cd "$LG_CWD" || exit 0
  claude -p --resume "$LG_SID" "$LG_PROMPT"
' >>"$LG_HOME/headless-resume.log" 2>&1 &
# Hand the marker to the detached run, which holds it until claude exits. That
# also stops the headless run re-arming itself if it hits the limit in turn.
printf '%s' "$!" >"$marker" 2>/dev/null
disown 2>/dev/null || true

exit 0
