---
description: Release a parked limit-guard sleeper without waking the session, and stop a pending headless resume
allowed-tools: Bash
---

!`bash "${CLAUDE_PLUGIN_ROOT:-}/scripts/limitguard" cancel 2>/dev/null || bash "$HOME/.claude/limit-guard/run.sh" limitguard cancel`

Report the result in one line. The sleeper checks for the cancel flag every 30
seconds, so it exits within that — it does not stop instantly. If the output
says a headless resume was stopped, say so too; that one stops at once.
