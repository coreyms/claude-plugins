---
description: Wire up the limit-guard status line — required once after installing
allowed-tools: Bash
---

!`bash "${CLAUDE_PLUGIN_ROOT:-}/scripts/limitguard" install`

Report what it wired up. Then tell the user the two things that matter:

1. **Restart Claude Code.** The status line is read at startup, so the guard is
   blind until then.
2. The guard only sees usage numbers through that status line — no hook receives
   them — so if they later replace their status line by hand, the guard goes
   inert.

If the output warned that the CLI directory is not on their PATH, mention that
`/limit-guard:status` works regardless.
