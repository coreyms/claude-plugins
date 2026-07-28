---
description: What limit-guard sees — usage windows, and whether a sleeper is parked
allowed-tools: Bash
---

!`bash "${CLAUDE_PLUGIN_ROOT:-}/scripts/limitguard" status 2>/dev/null || bash "$HOME/.claude/limit-guard/run.sh" limitguard status`

Relay the report above. Call out anything that means the guard would not actually
fire tonight: a stale sample, a missing meter, `enabled false`, or a 7-day window
past the abort threshold. If everything is healthy, say so in one line — do not
pad it.
