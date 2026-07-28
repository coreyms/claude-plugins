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
if printf '%s' "$input" | jq -e '.rate_limits.five_hour.resets_at? // empty' >/dev/null 2>&1; then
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

IFS=$'\t' read -r dir model effort ctx five_pct five_reset week_pct <<<"$(
  printf '%s' "$input" | jq -r '[
    (.workspace.current_dir // .cwd // "" | split("/") | last),
    (.model.display_name // ""),
    (.effort.level // ""),
    (.context_window.used_percentage // ""),
    (.rate_limits.five_hour.used_percentage // ""),
    (.rate_limits.five_hour.resets_at // ""),
    (.rate_limits.seven_day.used_percentage // "")
  ] | @tsv' 2>/dev/null
)"

DIM=$'\033[2m'; RST=$'\033[0m'; YEL=$'\033[33m'; RED=$'\033[31m'; CYA=$'\033[36m'
sep="${DIM} · ${RST}"
out=""

[ -n "${dir:-}" ] && out="${CYA}${dir}${RST}"

branch=$(git -C "$(printf '%s' "$input" | jq -r '.workspace.current_dir // .cwd // "."')" \
  --no-optional-locks rev-parse --abbrev-ref HEAD 2>/dev/null)
[ -n "$branch" ] && [ "$branch" != "HEAD" ] && out="${out}${DIM} ⑂${branch}${RST}"

if [ -n "${model:-}" ]; then
  m="$model"
  [ -n "${effort:-}" ] && m="$m ${effort}"
  out="${out}${sep}${DIM}${m}${RST}"
fi

if [ -n "${ctx:-}" ]; then
  out="${out}${sep}${DIM}ctx $(printf '%.0f' "$ctx")%${RST}"
fi

# 5-hour window: the one that actually stops an overnight run.
if [ -n "${five_pct:-}" ]; then
  pause_at=$(lg_cfg pauseAtPercent 95)
  colour="$DIM"
  lg_gte "$five_pct" "$(awk -v p="$pause_at" 'BEGIN{print p-20}')" && colour="$YEL"
  lg_gte "$five_pct" "$pause_at" && colour="$RED"
  chunk="5h $(printf '%.0f' "$five_pct")%"
  if [ -n "${five_reset:-}" ]; then
    remain=$(( five_reset - $(lg_now) ))
    [ "$remain" -gt 0 ] && chunk="$chunk ↻$(lg_dur "$remain")"
  fi
  out="${out}${sep}${colour}${chunk}${RST}"
fi

# 7-day window: if this one is spent, waiting out a 5-hour reset buys nothing.
if [ -n "${week_pct:-}" ]; then
  colour="$DIM"
  lg_gte "$week_pct" 85 && colour="$YEL"
  lg_gte "$week_pct" "$(lg_cfg weeklyAbortPercent 97)" && colour="$RED"
  out="${out}${sep}${colour}7d $(printf '%.0f' "$week_pct")%${RST}"
fi

if [ -f "$LG_ARMED" ]; then
  wake=$(jq -r '.wake_at // empty' "$LG_ARMED" 2>/dev/null)
  [ -n "$wake" ] && out="${out}${sep}${YEL}⏸ resumes $(lg_fmt_time "$wake")${RST}"
fi

lg_enabled || out="${out}${sep}${DIM}guard off${RST}"

printf '%s' "$out"
