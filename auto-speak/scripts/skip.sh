#!/bin/bash
# Skip the turn auto-speak is reading right now and move on to the next queued
# one. The queue is left alone - this is "next", where stop.sh is "silence".
#
# Self-contained for the same reason as stop.sh: a copy of this file works from
# a Keyboard Maestro button, a Stream Deck key, a Shortcuts action or a terminal,
# with no Claude running.
#
# How: the drainer reads death-by-SIGUSR1 as "skip" and every other signal as
# "stop and purge". Needs auto-speak 1.13.0 or later - an older drainer treats
# any signal as a full stop.

export PATH="/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

QUEUE_DIR=/tmp/auto-speak-queue
queued=$(ls "$QUEUE_DIR"/*.speak 2>/dev/null | wc -l | tr -d ' ')

if killall -USR1 say 2>/dev/null; then
    echo "auto-speak skipped; ${queued:-0} still queued"
else
    echo "auto-speak: nothing was playing"
fi

# Only when a Claude session is the caller (the /auto-speak:skip path): keep the
# confirmation of the skip from joining the queue it was meant to shorten.
if [ -n "${CLAUDE_CODE_SESSION_ID:-}" ]; then
    touch "/tmp/auto-speak-skip-next.$CLAUDE_CODE_SESSION_ID" 2>/dev/null
fi

exit 0
