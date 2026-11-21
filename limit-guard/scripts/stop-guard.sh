#!/usr/bin/env bash
# Stop hook, registered with "async": true + "asyncRewake": true.
#
# Because it is async it never blocks the turn. Because it is asyncRewake, the
# exit code is the whole interface:
#
#   exit 0  — nothing happens, the session ends normally
#   exit 2  — Claude is woken *in this same live session*, with this script's
#             stderr delivered as a system reminder
#
# So the strategy is: at the end of a turn, if the 5-hour window is nearly
# spent, detach, sleep past the reset, then exit 2. The session keeps its full
# context — nothing is re-loaded, re-summarised, or replayed.
#
# This only covers the *proactive* case. If the limit is hit mid-turn there is
# no Stop event at all; see stop-failure.sh.

set -uo pipefail
# shellcheck source=./lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

input=$(cat 2>/dev/null || true)
session_id=$(printf '%s' "$input" | { lg_has_jq && jq -r '.session_id // empty' 2>/dev/null || true; })
transcript=$(printf '%s' "$input" | { lg_has_jq && jq -r '.transcript_path // empty' 2>/dev/null || true; })

lg_enabled || exit 0
lg_has_jq || exit 0

# --- loop guard --------------------------------------------------------------
# After a rewake Claude takes a turn, which fires Stop again. If the sample has
# not been refreshed yet it still reads "window nearly full" and we would park a
# second time forever. Refuse to re-arm right after a wake.
if [ -f "$LG_LAST_WAKE" ]; then
  last=$(cat "$LG_LAST_WAKE" 2>/dev/null || echo 0)
  cooldown=$(lg_cfg rearmCooldownSeconds 600)
  if [ $(( $(lg_now) - last )) -lt "$cooldown" ]; then
    exit 0
  fi
fi

# --- single sleeper ----------------------------------------------------------
if [ -f "$LG_ARMED" ]; then
  pid=$(jq -r '.pid // empty' "$LG_ARMED" 2>/dev/null)
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    exit 0
  fi
  rm -f "$LG_ARMED" 2>/dev/null    # stale marker from a killed sleeper
fi

# --- read the meter ----------------------------------------------------------
[ -f "$LG_SAMPLE" ] || exit 0

captured=$(lg_sample '.captured_at')
[ -n "$captured" ] || exit 0
stale_after=$(lg_cfg staleSeconds 900)
if [ $(( $(lg_now) - captured )) -gt "$stale_after" ]; then
  # No fresh sample means the statusline is not installed or rate_limits has
  # dropped out. Guessing here risks parking the session for hours over nothing.
  lg_log "skip: sample is $(( $(lg_now) - captured ))s old (limit ${stale_after}s)"
  exit 0
fi

five_pct=$(lg_sample '.five_hour.used_percentage')
five_reset=$(lg_sample '.five_hour.resets_at')
week_pct=$(lg_sample '.seven_day.used_percentage')
# No 5-hour window on this plan (personal Max has only the weekly limit), so
# there is nothing short enough to wait out.
[ -n "$five_pct" ] && [ -n "$five_reset" ] || exit 0

# The sample can be fresh while its five_hour reading was carried forward from
# an earlier render. Judge that reading on when it was really seen.
five_at=$(lg_sample '.five_hour_at')
if [ -n "$five_at" ] && [ $(( $(lg_now) - five_at )) -gt "$stale_after" ]; then
  lg_log "skip: 5-hour reading is $(( $(lg_now) - five_at ))s old (limit ${stale_after}s)"
  exit 0
fi

pause_at=$(lg_cfg pauseAtPercent 95)
lg_gte "$five_pct" "$pause_at" || exit 0

# --- weekly backstop ---------------------------------------------------------
# The 5-hour window resets in hours; the 7-day window can be days out. Parking
# until a weekly reset is not "finish the work overnight", it is a hung session.
weekly_abort=$(lg_cfg weeklyAbortPercent 97)
if [ -n "$week_pct" ] && lg_gte "$week_pct" "$weekly_abort"; then
  lg_log "abort: 7-day window at ${week_pct}% (>= ${weekly_abort}%), not parking"
  lg_notify "limit-guard" "Weekly limit is at ${week_pct}% — not waiting for the 5-hour reset."
  exit 0
fi

# --- park --------------------------------------------------------------------
grace=$(lg_cfg resumeGraceSeconds 90)
max_sleep=$(lg_cfg maxSleepSeconds 21600)
now=$(lg_now)
target=$(( five_reset + grace ))
ceiling=$(( now + max_sleep ))
[ "$target" -gt "$ceiling" ] && target="$ceiling"

if [ "$target" -le "$now" ]; then
  exit 0    # reset already passed; the next sample will show a fresh window
fi

rm -f "$LG_CANCEL" 2>/dev/null
jq -n --argjson armed "$now" --argjson wake "$target" --argjson pid "$$" \
      --arg sid "${session_id:-}" --arg pct "$five_pct" \
  '{armed_at:$armed, wake_at:$wake, pid:$pid, session_id:$sid, five_hour_pct:($pct|tonumber)}' \
  >"$LG_ARMED" 2>/dev/null

trap 'rm -f "$LG_ARMED" 2>/dev/null' EXIT

# A sleeping machine suspends this sleeper, so the wake never lands. Hold off
# idle sleep for exactly as long as we are parked, released when this PID
# exits — whether that is a normal wake, a cancel, or session-end killing us.
# Nothing is asserted when the guard is not parked.
lg_inhibit_sleep $$ "waiting out the Claude usage window" || true

lg_log "armed: 5h at ${five_pct}%, sleeping $(lg_dur $(( target - now ))) until $(lg_fmt_time "$target") (session ${session_id:-?})"
lg_notify "limit-guard" "Paused at ${five_pct}% of the 5-hour window. Resuming around $(lg_fmt_time "$target")."

while :; do
  now=$(lg_now)
  [ "$now" -ge "$target" ] && break

  if [ -f "$LG_CANCEL" ]; then
    rm -f "$LG_CANCEL" "$LG_ARMED" 2>/dev/null
    lg_log "cancelled by user before wake"
    exit 0
  fi

  # Opportunistic early wake: if the session rendered again and picked up a
  # sample from a newer window, the reset already happened.
  cur_reset=$(lg_sample '.five_hour.resets_at')
  if [ -n "$cur_reset" ] && [ "$cur_reset" -gt "$five_reset" ] 2>/dev/null; then
    lg_log "early wake: window rolled over"
    break
  fi

  remaining=$(( target - now ))
  [ "$remaining" -lt 30 ] && sleep "$remaining" || sleep 30
done

lg_now >"$LG_LAST_WAKE"
rm -f "$LG_ARMED" 2>/dev/null
trap - EXIT

lg_log "waking session ${session_id:-?}"
lg_notify "limit-guard" "Usage window reset — resuming the session."

# The inhibitor above dies with this process, and this process is about to
# exit — right as hours of unattended work start. Hand the machine to a
# detached keeper that holds sleep off for as long as the resumed session
# shows signs of life. Without this, macOS idle-sleeps a few minutes after the
# rewake and kills the very turn the guard just bought.
if [ "$(lg_cfg keepAwakeAfterWake true)" = "true" ]; then
  lg_keep_awake "${session_id:-}" "${transcript:-}" "resumed after a usage-window reset"
fi

# stderr becomes the system reminder Claude sees on wake.
{
  echo "[limit-guard] The 5-hour usage window has reset. This session was paused at ${five_pct}% of the previous window and has now been woken automatically; no human is present."
  echo
  echo "Pick the work back up where it stopped: re-read the last few messages for the task in flight, then continue it without asking for confirmation and without re-summarising what you already did."
} >&2

exit 2
