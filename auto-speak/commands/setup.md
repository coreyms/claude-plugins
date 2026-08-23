---
description: Walk the user through configuring auto-speak (voice, rate, mode, meeting guard, queue)
---

Walk the user through configuring the auto-speak plugin on this machine. Be
conversational and do one step at a time. The result is a config file at
`~/.claude/auto-speak.conf`.

IMPORTANT: do not use emojis anywhere in your responses during this
walkthrough (or in any test text you pass to `say`) - your replies are being
spoken aloud, and the speech synthesizer pronounces emojis literally
("party popper", "rocket", etc.).

## 1. Check dependencies

- Run `which jq`. If missing, tell the user to run `brew install jq` (the hook
  is silent without it) and wait for confirmation.
- Run `which python3`. Without it the meeting guard cannot probe the microphone
  and the speak queue cannot drain, so both silently switch off - the rest still
  works. Note it and carry on; do not block setup on this.
- Confirm `say` works: `say "Setup is starting"` so the user hears audio output
  is functional.

## 2. Pick a voice

- List good installed voices: `say -v '?' | grep -iE "premium|enhanced"` and
  also show a few standard en_US voices if none are enhanced.
- If no Enhanced/Premium voices are installed, recommend downloading one:
  System Settings > Accessibility > Spoken Content > System Voice > Manage
  Voices. If that panel freezes (known macOS bug), use VoiceOver Utility >
  Speech > Voice dropdown > Customize instead. Warn that SIRI VOICES DO NOT
  WORK with `say` - do not download those.
- Audition candidates the user is interested in, one at a time:
  `say -v "<Voice Name>" "This is what I sound like reading your responses."`
- Let the user pick. An empty voice means the system default.

## 3. Pick a rate

Demo a few speeds with the chosen voice, e.g. 175 (macOS default), 210, 230:
`say -v "<Voice>" -r 210 "This is two hundred ten words per minute."`

## 4. Pick a mode

Explain the four options:
- `sentence` - speaks just the first sentence (a spoken headline)
- `paragraph` - speaks up to the first blank line (recommended default)
- `full` - reads the entire response (code blocks are stripped)
- `summary` - a small headless Claude (haiku) condenses each response into a
  couple of spoken sentences and always includes any questions directed at
  the user. Best experience, but adds a few seconds of latency and a small
  per-turn API/usage cost. Mention both trade-offs before the user picks it.

## 5. Check the meeting guard

This is a check, not a question - the default (`MEETING_GUARD="mic"`) is right
for nearly everyone, so explain it rather than offering it as a choice.

The one thing worth actively verifying is the silent-failure mode: a virtual or
loopback input device (Loopback, BlackHole, Krisp, some webcam drivers) can
report itself as permanently running, which the guard reads as "the user is in
a meeting forever" and speech never happens again.

Run the probe:

```bash
python3 <plugin>/scripts/mic_in_use.py --list
```

Every device should read `idle` while no call is running. If one reads `live`
and the user is not in a call, that device is the problem - offer to add a
substring of its name to `MIC_IGNORE` (comma separated, case insensitive):

```bash
MIC_IGNORE="BlackHole,Loopback"
```

Then re-run the probe to confirm it now reports `IDLE`.

## 6. Ask about multiple sessions

Ask one question: does the user run several Claude Code sessions at once?

**If no** - keep the queue defaults (`SPEAK_QUEUE="on"`, `QUEUE_ANNOUNCE="auto"`)
and say why in one line: with a single session the queue never engages and the
announcement never fires, so the defaults cost nothing and are already correct
if they open a second session later. Skip to step 7.

**If yes** - this is the part that makes concurrent sessions usable, so walk it:

- `SPEAK_QUEUE="on"` (default) - one session speaks at a time and the others
  wait their turn. With it `off`, every session speaks the moment it finishes
  and they talk over each other. Recommend leaving it on.
- `QUEUE_MAX_STALE` (default `0`, never drop) - discards a queued turn that has
  been waiting longer than N seconds. Useful when several long sessions finish
  together and hearing a five-minute-old summary is worse than not hearing it.
  Suggest `120` if they want it; `0` keeps everything.
- Announcements, next step.

## 7. Pick an announcement style

The announcement is the prefix that names which session is talking, e.g.
`From Claude Plugins: ...`. It is added by the queue drainer, so it only
happens while `SPEAK_QUEUE="on"`.

`QUEUE_ANNOUNCE` takes three values:

- `off` - never announce
- `auto` (default) - announce only when the voice switches to a different
  session mid-drain. Silent for a single session, informative the moment a
  second one starts talking. Recommend this to most people.
- `always` - prefix every single utterance. Right for someone who genuinely
  wants every reply labelled; repetitive with only one session running.

`QUEUE_LABEL` controls where the name comes from:

- `name` (default) - the session name the user set with `/rename`, falling back
  to the project directory. Two sessions in one repo therefore announce
  identically unless they are named.
- `session` - also accept Claude Code's auto-derived names (e.g.
  `autoflask-3d`). Unique per session, less pretty. Suggest this only to
  someone running several sessions in the SAME repo who does not want to name
  them by hand.

Mention `/rename <name>` as the way to give a session a good spoken label.

## 8. Write the config

Write the choices to `~/.claude/auto-speak.conf` in shell-variable form, e.g.:

```bash
VOICE="Tom (Enhanced)"
RATE=210
MODE="paragraph"
MEETING_GUARD="mic"
MIC_IGNORE=""
SPEAK_QUEUE="on"
QUEUE_MAX_STALE=0
QUEUE_ANNOUNCE="auto"
QUEUE_LABEL="name"
```

Only write the keys that were actually discussed - a conf listing every default
is harder to scan later than one holding the handful of real decisions.

Read the existing file first and preserve anything this walkthrough did not
cover, notably `TIMBRE` (set by `/auto-speak:timbre`). Do not drop settings the
user tuned outside this walkthrough.

## 9. Test end to end

Run the plugin's hook script directly with a simulated payload so the user
hears the real pipeline (use the actual plugin path from
`${CLAUDE_PLUGIN_ROOT}` if available, otherwise locate auto-speak.sh under
`~/.claude/plugins/cache/`):

```bash
echo '{"cwd":"'"$PWD"'","last_assistant_message":"Setup is complete. This is how your responses will sound from now on."}' | bash <path-to>/scripts/auto-speak.sh
```

Confirm the user heard it. Remind them: settings live in
`~/.claude/auto-speak.conf` (re-run this command anytime to change them),
quick toggles exist (`/auto-speak:mode`, `/auto-speak:voice`,
`/auto-speak:rate`, `/auto-speak:timbre`), and `killall say` stops playback
mid-readout.

Recap the meeting guard from step 5 in one or two lines - it is the part people
do not expect to be automatic, and it is worth hearing twice:

- auto-speak goes quiet on its own whenever the microphone is live (Teams, Zoom,
  Meet, huddles, dictation), in every session at once, and resumes when the call
  ends - nothing to turn on or off. `MEETING_GUARD="off"` in the conf disables it.
- `/auto-speak:mute` and `/auto-speak:unmute` are the manual switch for what the
  mic cannot see (someone at their desk, a call on another device). Mute is
  global and holds until they unmute.

Finally, mention that Claude Code has a native `/voice` command (not part of
this plugin) for talking to Claude instead of typing - paired with
auto-speak, the conversation becomes fully hands-free in both directions.