# limit-guard

Stops a Claude Code session just before it burns through the 5-hour usage
window, sleeps until the window resets, then **wakes the same live session** and
carries on. No wrapper process, no `--resume`, no lost context.

Built for the case where you leave a long task running overnight and the limit
lands at 2am while you're asleep.

## limit-guard and Claude Code's built-in auto-continue

Since 2.1.234, Claude Code has its own answer to part of this problem: the
"Continue automatically at usage limit" setting in `/config`
(`autoContinueAtUsageLimit` in `settings.json`), on by default. If you only
want "carry on after the limit resets", the built-in does that and you do not
need this plugin.

**What the built-in does**, per the
[Claude Code docs](https://code.claude.com/docs/en/interactive-mode#wait-for-a-usage-limit-to-reset).
It reacts once a usage limit has stopped Claude mid-task. The session shows
`Usage limit reached` and `Continuing automatically at 3:45pm`, waits, and at
the reset prompts Claude to pick the task up where it stopped, in the same live
session. A few limits on it:

- It does not start a wait when the reset is more than 24 hours away, which
  rules out most weekly limits.
- After three automatic continues it stops until you send a prompt.
- It stops with a notice if your login changes during the wait (2.1.326).
- It does not keep the machine awake. If the computer sleeps for more than
  about 30 minutes and the limit resets in that time, it waits for you to press
  Enter.

**What limit-guard adds.**

- **It parks before the limit, not at it.** At the end of a turn, once the
  5-hour window is at `pauseAtPercent` (95), it waits and wakes the session 90
  seconds after the reset. The turn finishes cleanly instead of being cut off
  mid-step. It only checks at the end of a turn, so a long turn can still run
  into the limit; see [the gap](#the-gap-limits-hit-mid-turn).
- **It keeps the machine awake**, while parked and for the resumed run
  afterwards. See [Sleep](#sleep). This covers limit-guard's own park, not the
  built-in's wait.
- **It will not wait on the weekly limit.** Above `weeklyAbortPercent` it
  refuses to park and tells you.
- **A meter.** The status line shows 5-hour and 7-day usage and the countdown
  to the reset.
- **Controls.** `/limit-guard:status`, `test`, `cancel`, `on` and `off`.
- **A notice when the limit is hit mid-turn**, and an optional headless run.

**Running both.** Leave the built-in on. They cover different cases: limit-guard
handles the clean stop at the end of a turn, and the built-in handles the
mid-turn hit, which limit-guard cannot recover in the live session. What follows
comes from the author's own session logs (2.1.284 to 2.1.325), not from Claude
Code's documentation:

| Situation | What happened |
|---|---|
| limit-guard parks and the session stays idle | Only limit-guard wakes it. No request was refused, so the built-in has nothing to continue. Four parks, no built-in continue. |
| limit-guard parks, then the session takes another turn anyway (a background agent reports back, or you type) and that turn hits the limit | Both fire: the built-in at the reset, limit-guard 90 seconds later. Seen twice. The second wake was a redundant nudge: once a two-second turn that said the work was already resumed, once folded into the turn already running. No work was repeated either time, but two cases are not a guarantee. |
| No park, limit hit mid-turn | The built-in continues the session. limit-guard's notice is not reliable here: it fired alongside the built-in's wait on 2.1.312 and did not in one case on 2.1.322. |

Two cautions:

- **Do not set `headlessResume: true` while the built-in is on.** It would start
  a `claude -p --resume` run on the same session the built-in is already
  continuing in your terminal. The docs say two runs on one session write to
  one transcript and messages from one can go missing. This is read from the
  code and the docs, not tested.
- **Unconfirmed:** whether a limit-guard wake counts toward the built-in's cap
  of three continues, or resets it. The docs do not cover hooks waking a
  session during a wait.

Turn the built-in off only if you want limit-guard to be the one thing that
restarts work. A limit hit mid-turn will then stop the session until you come
back.

## How it works

Three facts about Claude Code make this possible without an external supervisor:

1. `rate_limits` — `five_hour` / `seven_day`, each with `used_percentage` and a
   `resets_at` epoch — is passed to the **statusLine command** on every render.
   It is the only place the harness exposes the numbers. No hook receives them.
   Which windows arrive depends on the plan: see [Plans](#plans).
2. Command hooks support **`async` + `asyncRewake`**. Such a hook is detached
   from the turn, and if it later exits with **code 2**, Claude is woken in the
   same session with the hook's stderr delivered as a system reminder.
3. Hooks are shell commands run by the harness, so they still work when the
   model itself cannot.

So:

```
statusline.sh   every render → captures rate_limits → ~/.claude/limit-guard/rate-limits.json
stop-guard.sh   end of turn  → if 5h window ≥ 95%, detach and sleep past resets_at
                             → exit 2 → session wakes and continues
keep-awake.sh   after a wake → holds idle sleep off while the resumed run works
```

The session never dies, so nothing is reloaded or re-summarised. It picks up
mid-task with the full conversation intact.

## Install

In Claude Code:

```
/plugin marketplace add coreyms/claude-plugins
/plugin install limit-guard@toolshed
/limit-guard:install
```

That last step wires up the status line, which the guard cannot work without: it
is the only place Claude Code hands out the usage numbers.

### Then restart Claude Code

Not optional, and both halves of the plugin need it:

- **The status line** is set by writing `statusLine` into `settings.json`, and
  that key is read at startup. Until you restart, the line you are looking at is
  the one the session started with.
- **The hooks** are registered from `hooks.json` at session start, so a plugin
  installed mid-session has none of them live yet — including the `Stop` hook
  that does the actual parking.

So between installing and restarting, the guard is inert. It is not broken and
there is nothing to fix; it simply has no line to read and no hook to fire.

After the restart, two checks. `/limit-guard:status` should report a sample only
a few seconds old, with both windows filled in:

```
sample    3s old
  5-hour  59.0% used, resets 14:20 (in 3h16m)
  7-day   34.0% used
```

On a plan with no 5-hour limit (see [Plans](#plans)) the first line reads
`5-hour  not reported for this account` instead, and that is correct.

And the line itself should have grown `5h:`, `reset:` and `7d:` chunks. If
`status` shows windows but the line does not, that is a real bug worth reporting
— it is what 0.4.2 fixed.

`install` also drops a `limitguard` command in `~/.local/bin` for use from a
plain terminal, and preserves any status line you already had by re-invoking it
through the `delegate` config key.

### How the commands find the plugin

Worth knowing if you are writing a plugin of your own, because it is not
obvious. `${CLAUDE_PLUGIN_ROOT}` is expanded for **hooks**, but not for a slash
command's `` !`...` `` pre-execution, so a command cannot use it to reach its own
plugin's scripts. Everything here goes through a fixed path instead,
`~/.claude/limit-guard/run.sh`, which resolves the newest installed copy and so
survives plugin upgrades. A `SessionStart` hook writes that shim, since a hook is
the one place with the variable needed to find it. `/limit-guard:install`
additionally scans the plugin cache directly, so it works on a fresh install
before any hook has had a chance to run.

## Commands

| slash command | what it does |
|---|---|
| `/limit-guard:status` | usage windows, whether a sleeper is parked, whether the guard would actually fire |
| `/limit-guard:test [sec]` | fake a spent window so the next turn parks and rewakes |
| `/limit-guard:cancel` | release a parked sleeper without waking the session, and stop a pending headless resume |
| `/limit-guard:off` / `:on` | toggle the guard |
| `/limit-guard:install` | wire up the status line (run once) |

The same verbs work from a terminal as `limitguard <verb>`, plus `log` and
`uninstall`.

## Surviving upgrades

`settings.json` cannot point straight at the plugin: it lives in a
version-stamped cache directory, so a hard path there breaks on the next
upgrade — and it breaks *silently*, because a dead status line just means the
sample stops refreshing and the guard quietly stops guarding.

So `install` writes `~/.claude/limit-guard/run.sh`, a shim that resolves the
newest installed copy at run time, and points `settings.json` at that. Nothing
outside the plugin cache ever names a version. `run.sh --which` prints what it
resolves to; `LG_DEV_ROOT=/path/to/scripts` overrides it for local work.

`limitguard install` points `~/.claude/settings.json` at the statusline (backing
up the file first) and seeds `~/.claude/limit-guard.json`. If you already had a
statusline it is preserved and re-invoked via the `delegate` config key.

Restart Claude Code, then:

```sh
limitguard status
```

## The line

<img src="docs/statusline.png" width="900"
     alt="The limit-guard status line: gold Limit-Guard badge, model, effort level,
          project directory, context percentage, five-hour usage, reset countdown,
          and seven-day usage">

<sub>The <code>pd:</code> chunk is blurred out here; it normally shows the project directory name.</sub>

Every chunk, including the two optional ones:

```
Limit-Guard · Fable 5 · High · pd: bonerutter · cwd: BoneRutterGPU · ctx: 11% · 5h: 17% · reset: ↻4h37m · 7d: 13%
```

- **`Limit-Guard`** — static gold badge, always first: a reminder of what is
  rendering the line
- **effort** — light blue for Low deepening to bright blue at X-High, purple at
  the top tier
- **`pd:`** — the project root; **`cwd:`** — the shell's current directory,
  shown only when it has wandered away from the root (it follows every `cd`
  the session makes)
- **percentages** (`ctx:` `5h:` `7d:`) — one shared scale: green under 25%,
  yellow-green to 50%, gold to 70%, orange to 85%, red above
- **`reset:`** — teal countdown to the 5-hour reset, or to the 7-day reset on
  a plan that has no 5-hour window
- `⏸ resumes HH:MM` appears while parked, `guard off` while disabled

It re-renders whenever the conversation changes, at most every 300ms — near-
continuously while Claude streams, not at all while the session sits idle.
That is a local shell run each time, not an API call: the line costs no usage.

`5h:`, `reset:` and `7d:` come from `rate_limits`, which Claude Code does not
put in every render — it is missing before the first API response, and there
are reports of it dropping out entirely for some sessions. When it is absent the
line falls back to the last captured sample, so the numbers hold steady instead
of flickering in and out. Each window is only trusted while it is still the
current one: once its `resets_at` has passed its chunks disappear until a real
render brings fresh numbers. So a percentage can lag a render or two, and can
only ever under-report.

## Plans

Claude Code sends whichever windows the account actually has, and the line and
the guard follow the data rather than a plan setting — nothing to configure,
and switching accounts on one machine just works.

| Account | Sent | Line | Guard |
|---|---|---|---|
| Team / Enterprise seat | `five_hour` + `seven_day` | `5h: 17% · reset: ↻4h37m · 7d: 13%` | parks on the 5-hour window |
| Personal Max (no 5-hour session limit) | `seven_day` only | `7d: 65% · reset: ↻2d06h` | inert — see below |

With only a weekly limit there is no short window to wait out, so the guard has
nothing to park on; the line still meters the week and counts down to its
reset.

Per-model weekly usage (the "Current week (Fable)" row in `/usage`) is **not**
shown, because Claude Code does not put it in the status line payload. As of
2.1.339 that carries `five_hour`, `seven_day` and nothing model-scoped, checked
by recording the payload in a Haiku session and a Fable session. `seven_day` is
the all-models week.

## Verify it actually rewakes

`asyncRewake` behaviour is worth proving before you bet a night's work on it:

```sh
limitguard test 90     # fake a 99.4%-spent window resetting in 90s
```

Then in a Claude Code session, end a turn (say "ok"). The status line should
show `⏸ resumes HH:MM`, and about 90 seconds later the session should wake by
itself and continue. `limitguard log` shows what it decided.

While the test is pending, statusline capture is paused (renders arrive every
~300ms during streaming and would overwrite the fake sample before the Stop
hook could read it). Capture resumes on its own, or on `cancel` / `off`.

## Configuration — `~/.claude/limit-guard.json`

| key | default | meaning |
|---|---|---|
| `enabled` | `true` | master switch |
| `pauseAtPercent` | `95` | park when the 5-hour window reaches this |
| `weeklyAbortPercent` | `97` | if the 7-day window is this spent, refuse to park |
| `maxSleepSeconds` | `21600` | never sleep longer than this (6h) |
| `resumeGraceSeconds` | `90` | wait this long past `resets_at` before waking |
| `rearmCooldownSeconds` | `600` | don't re-park within this long of a wake |
| `staleSeconds` | `900` | ignore samples older than this |
| `notify` | `true` | desktop notification on park / wake (osascript / notify-send) |
| `caffeinate` | `true` | master switch for holding off idle sleep (see **Sleep**) |
| `keepAwakeAfterWake` | `true` | keep holding it off after a rewake, while the resumed run works |
| `keepAwakeWhileActive` | `false` | hold it off for every session, not just around a park |
| `keepAwakeMaxSeconds` | `18000` | hard ceiling on any one hold (5h) |
| `keepAwakeIdleSeconds` | `600` | release once the session has shown no activity for this long |
| `headlessResume` | `false` | see below |
| `headlessFallbackDelaySeconds` | `3600` | headless wait when no sample exists |
| `headlessPrompt` | *(continue the task)* | prompt the headless resume starts with |
| `delegate` | `""` | shell command that owns the status line instead |

## What it deliberately does not do

- **No model switching.** Hooks have no way to set the model, and the model is
  a deliberate per-project choice anyway.
- **No parking for the weekly limit.** The 5-hour window resets in hours; the
  7-day window can be days out. Above `weeklyAbortPercent` the guard refuses to
  park and tells you instead — a session hung until Thursday is not a feature.
- **No acting on a stale sample.** If `rate_limits` stops arriving (it is absent
  before the first API response, and there are open reports of it dropping out
  for Max/OAuth sessions) the guard goes inert rather than guessing.

## The gap: limits hit mid-turn

If the window empties in the middle of a turn there is no `Stop` event to hook,
so limit-guard cannot park. `StopFailure` (matcher `rate_limit`) can fire, but
Claude Code documents it as fire-and-forget: *"Output and exit code are
ignored."* A hook there cannot block, cannot rewake, cannot revive the turn.

That no longer means the session is lost. Since 2.1.234 Claude Code's own
"Continue automatically at usage limit" setting waits and continues the live
session, and this is the case it exists for. See
[the section above](#limit-guard-and-claude-codes-built-in-auto-continue).

`stop-failure.sh` records the event and notifies you, once per limit hit rather
than once per event: one hit can fire `StopFailure` many times when background
agents fail in turn.

Setting `headlessResume: true` makes it additionally sleep past the reset and
run `claude -p --resume <session_id>`. That is a headless run, not your live
terminal, and it starts billed work with nobody watching. Off by default, and
only worth turning on if the built-in is off. At most one headless run is armed
per session, `limitguard status` shows it while it waits, and `cancel` and `off`
stop it.

Keeping `pauseAtPercent` at 95 or below makes this path less likely. It does not
close it: a turn that starts under the threshold can still run through the
limit, and a parked session still takes turns when a background agent reports
back.

## Sleep

An overnight run has two ways to die on a sleeping machine, and they need
separate answers. macOS ships the tool for both — `caffeinate`, built in since
forever. Nothing extra to install; Amphetamine and friends are not needed.

**While parked.** A sleeping machine suspends the sleeper, so the wake never
lands. On parking, the guard runs

```sh
caffeinate -i -w $$ &                                        # macOS
systemd-inhibit --what=idle:sleep ... tail --pid=$$ ... &    # Linux
```

where `$$` is the sleeper's own PID. Both release when that process exits —
normal wake, cancel, or `session-end.sh` killing it — so nothing is asserted
while the guard is idle and there is no wrapper to remember.

**While working.** That inhibitor dies with the sleeper, which exits at the
instant it wakes Claude — precisely when hours of unattended work begin. Claude
Code takes out its own short assertion per request, but those lapse in the gaps
between requests and through long thinking, and the machine idle-sleeps a few
minutes later:

```
23:21:30  guard wakes the session, releases its inhibitor
23:25:28  Entering Sleep state due to 'Idle Sleep'
          → API Error: Your computer went to sleep mid-response
```

So the rewake hands off to `keep-awake.sh`, a detached process that holds the
same inhibitor across the resumed stretch. It is not a fixed timer: it watches
the transcript's mtime and the statusline's sample as two independent
heartbeats and lets go once both go quiet for `keepAwakeIdleSeconds`, so a run
that finishes at 2am does not hold the laptop awake until morning.
`keepAwakeMaxSeconds` is the hard ceiling either way, and the status line shows
`☕ awake` while a hold is active.

Set `"keepAwakeWhileActive": true` to hold sleep off for the whole session
rather than only around a park — right for a machine dedicated to unattended
runs, wrong for everyday use, hence off by default. `"caffeinate": false` turns
all of it off on both platforms.

This covers *idle* sleep only. **Closing the lid still sleeps the machine**,
inhibitors or not. Leave the lid open for runs you want to finish overnight.

## Platforms

| | park / rewake | sleep inhibitor | notifications |
|---|---|---|---|
| macOS | ✓ | `caffeinate` | `osascript` |
| Linux | ✓ (plain bash + jq) | `systemd-inhibit` (systemd distros) | `notify-send` |
| Windows | untested — hooks run under Git Bash, so probably | none | none |

Everything platform-specific is behind a `command -v` check and degrades to a
silent no-op, so a missing tool never breaks the core park/rewake path.

## Multiple sessions

A sleeper wakes **only the session that parked it** — it is a child of that
session, and `exit 2` is delivered there. Nothing can rescue a session that was
already running before the plugin was installed, because both halves (the status
line and the Stop hook) are loaded at session start.

State is shared across sessions, which has two consequences:

- **One sleeper at a time, machine-wide.** If a session is parked, another
  session ending its turn will not park a second one.
- **Only the owning session releases it.** Quitting an unrelated window leaves a
  parked sleeper alone; `session-end.sh` matches on session id before killing
  anything.

## Gotchas

- **Quitting the session that parked kills its sleeper** (by design —
  `session-end.sh`, so it can't wake a session that no longer exists).
- Requires `jq`.

## Files

```
scripts/statusline.sh    the meter — captures rate_limits, renders the line
scripts/stop-guard.sh    the guard — parks and rewakes
scripts/stop-failure.sh  mid-turn limit hit — record, notify, optional headless
scripts/session-end.sh   release a parked sleeper when the session quits
scripts/limitguard       CLI: status / test / cancel / on / off / install / log
```

State lives in `~/.claude/limit-guard/`.
