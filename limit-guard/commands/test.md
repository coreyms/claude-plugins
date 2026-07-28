---
description: Fake a nearly-spent usage window so the next turn parks and rewakes
argument-hint: "[seconds, default 90]"
allowed-tools: Bash
---

!`bash "${CLAUDE_PLUGIN_ROOT:-}/scripts/limitguard" test $ARGUMENTS 2>/dev/null || bash "$HOME/.claude/limit-guard/run.sh" limitguard test $ARGUMENTS`

A fake sample is now on disk, and statusline capture is paused so streaming
renders cannot overwrite it. Tell the user to end this turn — the guard should
park immediately, the status line should show `⏸ resumes HH:MM`, and the session
should wake itself once the fake window "resets".

Then stop. Do not start other work: the park decision happens at the end of
*this* turn.
