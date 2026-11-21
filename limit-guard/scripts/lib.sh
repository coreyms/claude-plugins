#!/usr/bin/env bash
# Shared helpers for limit-guard. Sourced by every script; must never exit
# non-zero on its own, because a failing statusline or hook is worse than a
# missing feature.

LG_SCRIPTS="${LG_SCRIPTS:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
LG_HOME="${LG_HOME:-$HOME/.claude/limit-guard}"
LG_CONFIG="${LG_CONFIG:-$HOME/.claude/limit-guard.json}"

LG_SAMPLE="$LG_HOME/rate-limits.json"   # last good rate_limits sample
LG_ARMED="$LG_HOME/armed.json"          # present while a sleeper is parked
LG_CANCEL="$LG_HOME/cancel"             # touch to release a parked sleeper
LG_TEST_HOLD="$LG_HOME/test-hold"       # while unexpired, statusline keeps the fake test sample
LG_LAST_WAKE="$LG_HOME/last-wake"       # epoch of the last rewake, loop guard
LG_KEEPER="$LG_HOME/keep-awake.json"    # present while the post-wake inhibitor is held
LG_AWAKE_CANCEL="$LG_HOME/cancel-awake" # touch to release the keeper
LG_FAILURE="$LG_HOME/last-failure.json" # last StopFailure(rate_limit)
LG_LOG="$LG_HOME/limit-guard.log"

mkdir -p "$LG_HOME" 2>/dev/null || true

lg_now() { date +%s; }

lg_log() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >>"$LG_LOG" 2>/dev/null || true
  # Keep the log from growing without bound; cheap and only trims when large.
  if [ -f "$LG_LOG" ] && [ "$(wc -c <"$LG_LOG" 2>/dev/null || echo 0)" -gt 262144 ]; then
    tail -n 400 "$LG_LOG" >"$LG_LOG.tmp" 2>/dev/null && mv "$LG_LOG.tmp" "$LG_LOG"
  fi
}

lg_has_jq() { command -v jq >/dev/null 2>&1; }

# lg_cfg <key> <default> — read a scalar from the config file.
# Not `.[$k] // empty`: jq's // treats false like missing, which would make
# every default-true boolean (enabled, notify, caffeinate) impossible to turn off.
lg_cfg() {
  local key="$1" default="$2" val=""
  if [ -f "$LG_CONFIG" ] && lg_has_jq; then
    val=$(jq -r --arg k "$key" 'if has($k) and .[$k] != null then .[$k] else empty end' "$LG_CONFIG" 2>/dev/null)
  fi
  [ -n "$val" ] && [ "$val" != "null" ] && printf '%s' "$val" || printf '%s' "$default"
}

lg_enabled() {
  [ "$(lg_cfg enabled true)" = "true" ]
}

# lg_gte <a> <b> — float-safe "a >= b". Percentages arrive as e.g. 94.7.
lg_gte() {
  awk -v a="$1" -v b="$2" 'BEGIN { exit !(a + 0 >= b + 0) }'
}

# lg_fmt_time <epoch> — local clock time, portable across BSD/GNU date.
lg_fmt_time() {
  local e="$1"
  date -r "$e" '+%H:%M' 2>/dev/null || date -d "@$e" '+%H:%M' 2>/dev/null || printf '%s' "$e"
}

# lg_dur <seconds> — "2d05h" / "1h04m" / "7m" for human-facing output.
lg_dur() {
  local s="$1"
  [ "$s" -lt 0 ] 2>/dev/null && s=0
  if [ "$s" -ge 86400 ]; then
    printf '%dd%02dh' $((s / 86400)) $(((s % 86400) / 3600))
  elif [ "$s" -ge 3600 ]; then
    printf '%dh%02dm' $((s / 3600)) $(((s % 3600) / 60))
  else
    printf '%dm' $((s / 60))
  fi
}

# lg_sample <jq-path> — read a field from the last good sample, "" if absent.
lg_sample() {
  [ -f "$LG_SAMPLE" ] && lg_has_jq || return 0
  jq -r "$1 // empty" "$LG_SAMPLE" 2>/dev/null
}

# lg_mtime <file> — modification time as an epoch, "" if unreadable.
lg_mtime() {
  [ -e "$1" ] || return 0
  stat -f %m "$1" 2>/dev/null || stat -c %Y "$1" 2>/dev/null || true
}

# lg_inhibit_sleep <pid> <why> — hold off idle sleep for as long as <pid> lives.
#
# Backgrounded and tied to a PID rather than a timeout, so there is nothing to
# clean up and a crashed guard can never leave a machine pinned awake. macOS
# has caffeinate built in; Linux gets systemd-inhibit, whose inhibition lasts
# only while its child runs, so the child is `tail --pid` (GNU tail).
#
# Returns 1 when disabled by config or when the platform has no inhibitor at
# all, so callers can skip work that would then be pointless.
lg_inhibit_sleep() {
  local pid="$1" why="${2:-limit-guard}"
  [ "$(lg_cfg caffeinate true)" = "true" ] || return 1
  if command -v caffeinate >/dev/null 2>&1; then
    caffeinate -i -w "$pid" >/dev/null 2>&1 &
    lg_log "caffeinate -i held for pid $pid ($why)"
    return 0
  fi
  if command -v systemd-inhibit >/dev/null 2>&1; then
    systemd-inhibit --what=idle:sleep --who=limit-guard --why="$why" --mode=block \
      tail --pid="$pid" -f /dev/null >/dev/null 2>&1 &
    lg_log "systemd-inhibit held for pid $pid ($why)"
    return 0
  fi
  return 1
}

# lg_keep_awake <session-id> <transcript> <why> — start the detached keeper.
# No-op when one is already running, when the feature is off, or when the
# platform cannot inhibit sleep; never fails the caller.
lg_keep_awake() {
  [ "$(lg_cfg caffeinate true)" = "true" ] || return 0
  [ -f "$LG_SCRIPTS/keep-awake.sh" ] || return 0
  nohup bash "$LG_SCRIPTS/keep-awake.sh" "${1:-}" "${2:-}" "${3:-}" >/dev/null 2>&1 &
  disown 2>/dev/null || true
  return 0
}

# lg_notify <title> <message> — best-effort desktop notification.
# macOS: osascript. Linux: notify-send. Neither present: silently nothing.
lg_notify() {
  [ "$(lg_cfg notify true)" = "true" ] || return 0
  local title="${1//\"/}" msg="${2//\"/}"
  if command -v osascript >/dev/null 2>&1; then
    osascript -e "display notification \"$msg\" with title \"$title\"" >/dev/null 2>&1 || true
  elif command -v notify-send >/dev/null 2>&1; then
    notify-send "$title" "$msg" >/dev/null 2>&1 || true
  fi
}
