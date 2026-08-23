#!/usr/bin/env bash
# Holds off idle sleep while an unattended session is *working*.
#
# stop-guard.sh already inhibits sleep while it is parked — but it drops that
# inhibition the instant it wakes Claude, which is precisely when the hours of
# unattended work begin. On a Mac the gap is fatal: idle sleep lands a few
# minutes later and the turn dies with "Your computer went to sleep
# mid-response". Claude Code takes out its own short caffeinate assertion per
# request, but those expire in the gaps between requests and during long
# thinking, so they cannot carry an overnight run on their own.
#
# This runs detached, after the rewake, and holds the inhibitor across the whole
# resumed stretch. Deliberately not a fixed timer: it watches for signs of life
# and lets go once they stop, so a run that finishes at 2am does not hold a
# laptop awake until morning.
#
# usage: keep-awake.sh [session-id] [transcript-path] [reason]

set -uo pipefail
# shellcheck source=./lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

sid="${1:-}"
transcript="${2:-}"
reason="${3:-unattended session}"
[ -n "$reason" ] || reason="unattended session"

lg_enabled || exit 0

max=$(lg_cfg keepAwakeMaxSeconds 18000)
idle_limit=$(lg_cfg keepAwakeIdleSeconds 600)
deadline=$(( $(lg_now) + max ))

# --- one keeper per machine --------------------------------------------------
# The state directory is shared by every session, and a second inhibitor buys
# nothing: the first one is already holding the machine awake.
if [ -f "$LG_KEEPER" ] && lg_has_jq; then
  other=$(jq -r '.pid // empty' "$LG_KEEPER" 2>/dev/null)
  if [ -n "$other" ] && kill -0 "$other" 2>/dev/null; then
    exit 0
  fi
  rm -f "$LG_KEEPER" 2>/dev/null    # stale marker from a killed keeper
fi

# Nothing on this platform can inhibit sleep, so there is nothing to guard —
# exit instead of spinning a loop that would hold nothing for five hours.
lg_inhibit_sleep $$ "$reason" || exit 0

rm -f "$LG_AWAKE_CANCEL" 2>/dev/null
if lg_has_jq; then
  jq -n --argjson pid $$ --argjson started "$(lg_now)" --argjson until "$deadline" \
        --arg sid "$sid" --arg why "$reason" \
    '{pid:$pid, started_at:$started, deadline:$until, session_id:$sid, reason:$why}' \
    >"$LG_KEEPER" 2>/dev/null
fi
trap 'rm -f "$LG_KEEPER" 2>/dev/null' EXIT

lg_log "keep-awake: holding up to $(lg_dur "$max") for ${reason} (session ${sid:-?})"

# --- hold --------------------------------------------------------------------
# Two independent signs of life, because each alone has a blind spot: the
# transcript only grows when a message lands, so it stalls through a long tool
# call, and the statusline sample only refreshes while the session renders. The
# more recent of the two is the heartbeat.
while :; do
  now=$(lg_now)

  if [ "$now" -ge "$deadline" ]; then
    lg_log "keep-awake: hit the $(lg_dur "$max") ceiling, releasing"
    break
  fi

  if [ -f "$LG_AWAKE_CANCEL" ]; then
    rm -f "$LG_AWAKE_CANCEL" 2>/dev/null
    lg_log "keep-awake: released on request"
    break
  fi

  # A fresh park holds its own inhibitor for as long as it sleeps; hand over
  # rather than keep a second one alive alongside it.
  if [ -f "$LG_ARMED" ]; then
    lg_log "keep-awake: session parked again, handing over to the sleeper"
    break
  fi

  beat=""
  [ -n "$transcript" ] && beat=$(lg_mtime "$transcript")
  [ -n "$beat" ] || beat=0
  sample=$(lg_sample '.captured_at')
  if [ -n "$sample" ] && [ "$sample" -gt "$beat" ] 2>/dev/null; then
    beat="$sample"
  fi

  # beat of 0 means neither signal is readable at all. Rather than release
  # immediately — which would reintroduce the bug this script exists to fix —
  # fall back to holding until the ceiling.
  if [ "$beat" -gt 0 ] 2>/dev/null && [ $(( now - beat )) -gt "$idle_limit" ]; then
    lg_log "keep-awake: no activity for $(lg_dur $(( now - beat ))), releasing"
    break
  fi

  sleep 30
done

exit 0
