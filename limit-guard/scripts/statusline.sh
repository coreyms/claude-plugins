#!/usr/bin/env bash
# Status line + the meter the rest of the plugin runs on.
#
# `rate_limits` is only handed to the statusLine command — no hook receives it —
# so this script is the single place the numbers can be captured. It persists
# each good sample to disk where the Stop hook can read it.
#
# Runs on every render. Keep it to one jq pass and never let it fail loudly.

set -uo pipefail
# shellcheck source=./lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

input=$(cat)

if ! lg_has_jq; then
  printf 'limit-guard: jq not found'
  exit 0
fi

# --- capture -----------------------------------------------------------------
# Only overwrite the sample when rate_limits is actually present. It is absent
# before the first API response, and there are open reports of it dropping out
# for Max/OAuth sessions entirely. Clobbering a good sample with nulls would
# silently disarm the guard; letting the old sample go stale is the safe
# failure, because the Stop hook refuses to act on a stale sample.
#
# `limitguard test` plants a fake sample, and this capture runs every ~300ms
# while Claude streams — it would clobber the fake before the Stop hook ever
# reads it. While the test hold is unexpired, render but do not capture.
capture=1
if [ -f "$LG_TEST_HOLD" ]; then
  hold_exp=$(cat "$LG_TEST_HOLD" 2>/dev/null || echo 0)
  if [ "$(lg_now)" -lt "${hold_exp:-0}" ] 2>/dev/null; then
    capture=0
  else
    rm -f "$LG_TEST_HOLD" 2>/dev/null
  fi
fi
if [ "$capture" -eq 1 ] && printf '%s' "$input" | jq -e '.rate_limits.five_hour.resets_at? // empty' >/dev/null 2>&1; then
  printf '%s' "$input" | jq -c --argjson now "$(lg_now)" '{
    captured_at: $now,
    session_id: .session_id,
    five_hour: .rate_limits.five_hour,
    seven_day: (.rate_limits.seven_day // null)
  }' >"$LG_SAMPLE.$$.tmp" 2>/dev/null && mv -f "$LG_SAMPLE.$$.tmp" "$LG_SAMPLE" 2>/dev/null
fi

# --- render ------------------------------------------------------------------
# A user-supplied command can own the line; we still captured the sample above.
delegate=$(lg_cfg delegate "")
if [ -n "$delegate" ]; then
  printf '%s' "$input" | eval "$delegate"
  exit 0
fi

IFS=$'\t' read -r model effort pdir cdir ctx five_pct five_reset week_pct <<<"$(
  printf '%s' "$input" | jq -r '[
    (.model.display_name // ""),
    (.effort.level // ""),
    (.workspace.project_dir // "" | split("/") | last),
    (.workspace.current_dir // .cwd // "" | split("/") | last),
    (.context_window.used_percentage // ""),
    (.rate_limits.five_hour.used_percentage // ""),
    (.rate_limits.five_hour.resets_at // ""),
    (.rate_limits.seven_day.used_percentage // "")
  ] | map(if . == "" then "\u001f" else tostring end) | @tsv' 2>/dev/null
)"

# Tab is IFS whitespace, so read collapses genuinely empty fields and every
# later value shifts left. jq marks empties with \x1f instead; blank them here.
E=$'\x1f'
[ "${model:-}" = "$E" ]      && model=""
[ "${effort:-}" = "$E" ]     && effort=""
[ "${pdir:-}" = "$E" ]       && pdir=""
[ "${cdir:-}" = "$E" ]       && cdir=""
[ "${ctx:-}" = "$E" ]        && ctx=""
[ "${five_pct:-}" = "$E" ]   && five_pct=""
[ "${five_reset:-}" = "$E" ] && five_reset=""
[ "${week_pct:-}" = "$E" ]   && week_pct=""

# --- fall back to the last good sample ---------------------------------------
# rate_limits is absent from some renders (see the capture note above), which
# would blank the three usage chunks even though the sample on disk is fine -
# the file says 59% while the line says nothing. Read it back instead.
#
# Staleness is handled by the data rather than a timeout: the sample is only
# usable while the window it describes is still the current one. Once
# five_hour.resets_at has passed, the percentage describes a window that no
# longer exists, so the chunks drop out until a real render brings fresh
# numbers. resets_at is absolute, so the countdown stays correct meanwhile.
#
# The cost is that used_percentage can lag a render or two, and it can only
# ever under-report. Worth it: a number that flickers in and out is harder to
# read than one that is a few seconds behind.
if [ -z "${five_pct:-}" ] && [ -f "$LG_SAMPLE" ]; then
  IFS=$'\t' read -r five_pct five_reset week_pct <<<"$(
    jq -r --argjson now "$(lg_now)" '
      if (.five_hour.resets_at // 0) > $now
      then [ (.five_hour.used_percentage // ""),
             (.five_hour.resets_at // ""),
             (.seven_day.used_percentage // "") ]
      else ["", "", ""] end
      | map(if . == "" then "\u001f" else tostring end) | @tsv' "$LG_SAMPLE" 2>/dev/null
  )"
  [ "${five_pct:-}" = "$E" ]   && five_pct=""
  [ "${five_reset:-}" = "$E" ] && five_reset=""
  [ "${week_pct:-}" = "$E" ]   && week_pct=""
fi

DIM=$'\033[2m'; RST=$'\033[0m'; YEL=$'\033[33m'
GOLD=$'\033[38;5;178m'   # the Limit-Guard badge
LBL=$'\033[38;5;109m'    # field labels: pd: cwd: ctx: 5h: reset: 7d:
TEAL=$'\033[38;5;116m'   # reset countdown — the one cool hue no other field uses
sep="${DIM} · ${RST}"

out=""
app() { [ -n "$out" ] && out="${out}${sep}"; out="${out}$1"; }

# pct <n> — render "17%" on a green→red 256-colour scale by how spent it is.
pct() {
  awk -v p="$1" 'BEGIN{
    p += 0
    c = 196                    # red
    if      (p < 25) c = 114   # green
    else if (p < 50) c = 149   # yellow-green
    else if (p < 70) c = 178   # gold
    else if (p < 85) c = 208   # orange
    printf "\033[38;5;%dm%.0f%%\033[0m", c, p
  }'
}

# Static badge, not the session name — a reminder of what renders this line.
app "${GOLD}Limit-Guard${RST}"
[ -n "${model:-}" ] && app "${model}"

# Effort: light blue deepening to bright blue as it rises, purple at the top.
if [ -n "${effort:-}" ]; then
  case "$effort" in
    low)           ec=153 ;;
    medium)        ec=117 ;;
    high)          ec=75  ;;
    xhigh)         ec=33  ;;
    max|ultracode) ec=135 ;;
    *)             ec=250 ;;
  esac
  case "$effort" in
    xhigh) elabel="X-High" ;;
    *)     elabel="$(printf '%s' "$effort" | awk '{print toupper(substr($0,1,1)) substr($0,2)}')" ;;
  esac
  app "$(printf '\033[38;5;%dm%s' "$ec" "$elabel")${RST}"
fi

[ -n "${pdir:-}" ] && app "${LBL}pd:${RST} ${pdir}"
# The shell's cwd follows every cd the session makes; only worth a chunk when
# it has wandered away from the project root.
[ -n "${cdir:-}" ] && [ "$cdir" != "${pdir:-}" ] && app "${LBL}cwd:${RST} ${cdir}"

[ -n "${ctx:-}" ] && app "${LBL}ctx:${RST} $(pct "$ctx")"

[ -n "${five_pct:-}" ] && app "${LBL}5h:${RST} $(pct "$five_pct")"
if [ -n "${five_reset:-}" ]; then
  remain=$(( five_reset - $(lg_now) ))
  [ "$remain" -gt 0 ] && app "${LBL}reset:${RST} ${TEAL}↻$(lg_dur "$remain")${RST}"
fi

[ -n "${week_pct:-}" ] && app "${LBL}7d:${RST} $(pct "$week_pct")"

if [ -f "$LG_ARMED" ]; then
  wake=$(jq -r '.wake_at // empty' "$LG_ARMED" 2>/dev/null)
  [ -n "$wake" ] && app "${YEL}⏸ resumes $(lg_fmt_time "$wake")${RST}"
elif [ -f "$LG_KEEPER" ]; then
  # Only outside a park: while parked the ⏸ chunk already implies the hold.
  app "${DIM}☕ awake${RST}"
fi

lg_enabled || app "${DIM}guard off${RST}"

printf '%s' "$out"
