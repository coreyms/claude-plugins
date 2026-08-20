---
description: Wire up the limit-guard status line — required once after installing
allowed-tools: Bash
---

!`lg="${CLAUDE_PLUGIN_ROOT:-}/scripts/limitguard"; [ -f "$lg" ] || lg=$(ls -d "$HOME"/.claude/plugins/cache/*/limit-guard/*/scripts/limitguard 2>/dev/null | sort -V | tail -1); [ -f "$lg" ] || lg=$(ls -d "$HOME"/.claude/plugins/marketplaces/*/limit-guard/scripts/limitguard 2>/dev/null | head -1); if [ -f "$lg" ]; then bash "$lg" install; else echo "limit-guard: cannot find scripts/limitguard - check /plugin that limit-guard is installed"; fi`

Report what it wired up. Then tell the user the two things that matter:

1. **Restart Claude Code.** The status line is read at startup, so the guard is
   blind until then.
2. The guard only sees usage numbers through that status line — no hook receives
   them — so if they later replace their status line by hand, the guard goes
   inert.

If the output warned that the CLI directory is not on their PATH, mention that
`/limit-guard:status` works regardless.

If it could not find `scripts/limitguard` at all, the plugin is not installed -
send them to `/plugin`. That message is the only failure mode left: the command
looks for the script via `${CLAUDE_PLUGIN_ROOT}` first and falls back to
scanning the plugin cache, because that variable is expanded for hooks but not
for this pre-execution.
