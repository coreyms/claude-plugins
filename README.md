# claude-plugins

A small Claude Code plugin marketplace.

```
/plugin marketplace add coreyms/claude-plugins
```

## Plugins

### [limit-guard](limit-guard/) — don't lose the night to a usage limit

Stops a session just *before* it burns through the 5-hour usage window, sleeps
until the window resets, then **wakes the same live session** and carries on.

No wrapper process, no `--resume`, no lost context — the conversation is still
there, mid-task, when it wakes.

```
/plugin install limit-guard@corey-plugins
```

The hooks work as soon as the plugin is installed, but the guard is blind until
its status line is wired up — that is the only place Claude Code exposes the
usage numbers. Run this once, in the same session:

```
/limit-guard:install
```

Restart Claude Code, then check it with `/limit-guard:status`.

See [limit-guard/README.md](limit-guard/README.md) for how it works, the
configuration keys, and the one case it deliberately cannot cover (a limit hit
mid-turn).

## License

MIT — see [LICENSE](LICENSE).
