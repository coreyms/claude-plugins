---
description: Turn limit-guard back on
allowed-tools: Bash
---

!`bash "${CLAUDE_PLUGIN_ROOT:-}/scripts/limitguard" on 2>/dev/null || bash "$HOME/.claude/limit-guard/run.sh" limitguard on`

Confirm in one line.
