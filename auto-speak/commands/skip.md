---
description: Skip the turn being spoken right now and start the next queued one
---

End the utterance in flight and let the queue carry on with the next turn.
Nothing queued is dropped - for that, use `/auto-speak:stop`.

Run exactly this:

```bash
q=$(ls /tmp/auto-speak-queue/*.speak 2>/dev/null | wc -l | tr -d ' ')
killall -USR1 say 2>/dev/null
touch "/tmp/auto-speak-skip-next.${CLAUDE_CODE_SESSION_ID}" 2>/dev/null
echo "skipped; ${q} still queued"
true
```

- `killall -USR1 say` ends the audio you can hear. The drainer reads that one
  signal as "skip" and moves to the next item; any other signal (a plain
  `killall say`) still means stop and clear.
- The `touch` arms a one-shot skip so **this** reply is not added to the queue
  you just asked to get through faster.

Then confirm in ONE short line, mentioning how many turns are still queued.

## Notes

- Machine-wide: it skips whatever is playing, whichever session it came from.
- The same logic is shipped as `scripts/skip.sh` for hotkeys and buttons. If
  `auto-speak-skip` is on PATH, run that instead of the inline commands above.
