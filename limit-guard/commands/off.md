---
description: Turn limit-guard off — no parking, no auto-resume
allowed-tools: Bash
---

!`bash "${CLAUDE_PLUGIN_ROOT:-}/scripts/limitguard" off 2>/dev/null || bash "$HOME/.claude/limit-guard/run.sh" limitguard off`

Confirm in one line, and mention that this also released any parked sleeper,
stopped any headless resume that was waiting or running, and that
`/limit-guard:on` turns it back on.
